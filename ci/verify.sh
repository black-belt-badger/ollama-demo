#!/usr/bin/env bash
set -euo pipefail
IFS=$'\n\t'

export GHC_ENVIRONMENT=-
unset GHC_PACKAGE_PATH STACK_WORK STACK_YAML OLLAMA_API_KEY
for variable in "${!HSPEC_@}"; do
  unset -v "$variable"
done

stack_options=()
stack_plan=stack.yaml
plan_options=()
pair_options=()
candidate=
python_guard=false
while (( $# > 0 )); do
  case $1 in
    --lts-25.3)
      stack_plan=stack-lts-25.3.yaml
      plan_options=(--lts-25.3)
      pair_options=(--hackage)
      ;;
    --system-ghc|--no-install-ghc|--compiler=?*)
      stack_options+=("$1")
      ;;
    --compiler)
      if [[ -z ${2-} || $2 == -* ]]; then
        printf 'Expected a compiler after --compiler.\n' >&2
        exit 2
      fi
      stack_options+=("--compiler=$2")
      shift
      ;;
    --candidate)
      if [[ -n $candidate || -z ${2-} || ! -f $2 ]]; then
        printf 'Expected one existing Cabal archive after --candidate.\n' >&2
        exit 2
      fi
      candidate=$(realpath -- "$2")
      shift
      ;;
    --python-guard)
      python_guard=true
      ;;
    *)
      printf 'Unsupported verifier argument: %s\n' "$1" >&2
      exit 2
      ;;
  esac
  shift
done

check_revision_tree() (
  local scratch actual_tree expected_tree
  scratch=$(mktemp -d)
  trap 'rm -f -- "$scratch/index" "$scratch/index.lock"; rmdir -- "$scratch"' EXIT
  export GIT_INDEX_FILE="$scratch/index"
  # Read every tracked path through a fresh index without the caller's
  # assume-unchanged or skip-worktree flags or stat cache.
  local -a index_git=(git -c core.splitIndex=false -c core.sparseCheckout=false
    -c core.ignoreStat=false -c core.fsmonitor=false -c core.fileMode=true
    -c core.autocrlf=false)
  "${index_git[@]}" read-tree "$1"
  "${index_git[@]}" add --update -- .
  actual_tree=$("${index_git[@]}" write-tree)
  expected_tree=$(git rev-parse "$1^{tree}")
  if [[ $actual_tree != "$expected_tree" ]]; then
    printf 'Tracked files differ from revision %s.\n' "$1" >&2
    git diff-index --cached --name-status "$1" -- >&2
    exit 1
  fi
)

snapshot_revision() {
  local revision=$1 snapshot=$2 record mode kind object path
  mkdir -- "$snapshot"
  # Read raw blobs so checkout filters and archive export attributes cannot
  # change or omit the committed inputs used by the build.
  git --no-replace-objects ls-tree -rz "$revision" > "$work/snapshot-tree"
  while IFS= read -r -d '' record; do
    path=${record#*$'\t'}
    IFS=' ' read -r mode kind object <<< "${record%%$'\t'*}"
    case $mode in
      100644|100755) ;;
      *)
        printf 'Expected a regular tracked file for the release snapshot: %s (%s)\n' "$path" "$mode" >&2
        return 1
        ;;
    esac
    if [[ $path == */* ]]; then
      mkdir -p -- "$snapshot/${path%/*}"
    fi
    git --no-replace-objects cat-file "$kind" "$object" > "$snapshot/$path"
    chmod "${mode: -3}" -- "$snapshot/$path"
  done < "$work/snapshot-tree"
}

cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.."
root=$(pwd -P)
checkout=$root
revision=
if [[ $(git rev-parse --show-toplevel 2>/dev/null) == "$root" ]]; then
  revision=$(git rev-parse --verify HEAD 2>/dev/null || true)
fi
if "$python_guard" && [[ -z $revision || -n $candidate ]]; then
  printf '%s\n' 'The Python guard requires a Git checkout and freshly built archives.' >&2
  exit 1
fi
if [[ -v EXPECTED_SHA ]]; then
  if [[ -z $revision || $revision != "$EXPECTED_SHA" ]]; then
    printf 'Expected revision %s, found %s.\n' "$EXPECTED_SHA" "${revision:-no Git revision}" >&2
    exit 1
  fi
  status=$(git --no-optional-locks status --porcelain --untracked-files=all)
  if [[ -n $status ]]; then
    printf 'Expected a clean checkout for revision %s.\n%s\n' "$revision" "$status" >&2
    exit 1
  fi
  check_revision_tree "$revision"
fi

stack_project() {
  stack "${stack_options[@]}" --stack-yaml "$PWD/$stack_plan" --lock-file error-on-write "$@"
}

run_tests() {
  stack_project test ollama-demo \
    --run-tests --rerun-tests --no-copy-bins --test-arguments=--ignore-dot-hspec
}

output=${OLLAMA_DEMO_VERIFY_OUTPUT:-$root/.stack-work}
mkdir -p -- "$output"
work=$(mktemp -d -- "$(realpath -- "$output")/release.XXXXXXXX")
printf 'Release evidence at %s\n' "$work"
printf 'Checkout revision: %s\n' "${revision:-unavailable}" | tee "$work/revision.txt"
if [[ -v EXPECTED_SHA ]]; then
  snapshot_revision "$revision" "$work/checkout"
  cd -- "$work/checkout"
  root=$(pwd -P)
  printf 'Verifying committed snapshot at %s\n' "$root"
fi

# Isolate Stack settings while keeping the configured root and dependency cache.
printf '{}\n' > "$work/stack-config.yaml"
export STACK_CONFIG="$work/stack-config.yaml" STACK_GLOBAL_CONFIG="$work/stack-config.yaml"

if [[ $(hpack --numeric-version) != 0.39.6 ]]; then
  printf 'Hpack 0.39.6 is required to verify the generated Cabal file.\n' >&2
  exit 1
fi
# Regenerate without editing the checkout, before Stack can run Hpack.
hpack --force . - > "$work/ollama-demo.cabal"
diff -u -- ollama-demo.cabal "$work/ollama-demo.cabal"
cabal check

prefix="ollama-demo-$(awk '$1 == "version:" { print $2; exit }' ollama-demo.cabal)"
mkdir -- "$work/cabal"
if [[ -n $candidate ]]; then
  cp -- "$candidate" "$work/cabal/$prefix.tar.gz"
  printf 'Supplied Cabal candidate: %s\n' "$candidate"
fi

if [[ -z $candidate ]]; then
  cabal sdist --ignore-project --builddir="$work/cabal-dist" --output-directory="$work/cabal"
  mkdir -- "$work/stack"
  stack_project sdist --tar-dir "$work/stack"
fi

verify_archive() (
  local archive unpacked source file unexpected_dirs
  local -a archives=("$1"/ollama-demo-*.tar.gz)
  if [[ ${#archives[@]} != 1 || ! -f ${archives[0]} ]]; then
    printf 'Expected one source distribution in %s\n' "$1" >&2
    exit 1
  fi
  archive=${archives[0]}
  printf '\nVerifying %s\n' "$archive"
  sha256sum -- "$archive" | tee "$1/sha256.txt"
  if [[ $(od -An -N3 -tx1 -- "$archive" | tr -d '[:space:]') != 1f8b08 ]]; then
    printf 'Expected a gzip source distribution: %s\n' "$archive" >&2
    exit 1
  fi
  gzip -t -- "$archive"
  tar -tzf "$archive" | LC_ALL=C sort > "$1/contents.txt"
  sed "s@^@$prefix/@" "$root/ci/sdist-files.txt" | LC_ALL=C sort > "$1/expected.txt"
  diff -u -- "$1/expected.txt" <(sed '/\/$/d' "$1/contents.txt")
  # Tools can emit explicit directory entries for the package's parent paths.
  awk '{ path = $0; while (sub(/[^/]+$/, "", path) && path != "") {
    print path; sub(/\/$/, "", path)
  } }' "$1/expected.txt" | LC_ALL=C sort -u > "$1/expected-dirs.txt"
  unexpected_dirs=$(LC_ALL=C comm -23 <(sed -n '/\/$/p' "$1/contents.txt") "$1/expected-dirs.txt")
  if [[ -n $unexpected_dirs ]]; then
    printf 'Unexpected directories in %s:\n%s\n' "$archive" "$unexpected_dirs" >&2
    exit 1
  fi
  tar -tvzf "$archive" | awk '
    /^d.*\/$/ || /^-.*[^/]$/ { next }
    { print "Unexpected archive member: " $0; bad = 1 }
    END { exit bad }
  ' >&2
  unpacked="$1/unpacked"
  mkdir -- "$unpacked"
  tar -xzf "$archive" -C "$unpacked"
  source="$unpacked/$prefix"
  while IFS= read -r file; do
    cmp -- "$root/$file" "$source/$file"
  done < "$root/ci/sdist-files.txt"
)

verify_archive "$work/cabal"
if [[ -z $candidate ]]; then
  verify_archive "$work/stack"
fi
if "$python_guard"; then
  bash "$checkout/ci/python-guard.sh" "$work/cabal/$prefix.tar.gz" "$work/stack/$prefix.tar.gz" \
    | tee "$work/python-guard.jsonl"
fi

run_tests

# The checked archive trees share the same source bytes.
(
  cd -- "$work/cabal/unpacked"/ollama-demo-*
  cabal check
  bash ci/test-doc-links.sh --with-package "${plan_options[@]}" "${stack_options[@]}"
  run_tests
  if [[ $stack_plan == stack-lts-25.3.yaml ]]; then
    stack_project haddock --no-haddock-deps
  fi
  install_root=$(stack_project path --local-install-root)
  dist=$(stack_project path --dist-dir)
  mkdir -- "$work/cabal/bin"
  executable="$work/cabal/bin/ollama-demo"
  install -m 755 -- "$install_root/bin/ollama-demo" "$executable"

  # Resolve in the same project and compiler environment as the staged build.
  # Keep project paths out of the portable record.
  graph=$(stack_project ls dependencies json ollama-demo)
  {
    if [[ -v EXPECTED_SHA ]]; then
      printf 'Demo commit %s\n' "$revision"
    else
      printf 'Demo working tree (HEAD %s)\n' "${revision:-unavailable}"
    fi
    stack_project exec -- ghc --version
    stack_project exec -- bash ci/check-pair.sh "${pair_options[@]}" <<< "$graph"
    sha256sum -- "$stack_plan.lock"
    (cd -- "$work/cabal" && sha256sum -- "$prefix.tar.gz" bin/ollama-demo)
  } > "$work/cabal/inputs.txt"
  mv -- "$work/cabal/inputs.txt" "$work/cabal/bin/inputs.txt"
  cat -- "$work/cabal/bin/inputs.txt"

  # The evidence directory can itself be inside the checkout. Use fresh
  # working directories outside it, even with a checkout-local TMPDIR.
  unset TMPDIR
  stack_project exec -- bash ci/check-consumer.sh --installed "$dist/build/spec/spec" "$executable" \
    | tee "$work/cabal/consumer.txt"
  outside=$(mktemp -d)
  trap 'rmdir -- "$outside"' EXIT
  cd -- "$outside"
  env -i "$executable" --help +RTS -N2 -RTS | tee "$work/cabal/help.txt"
  awk '/^Usage:/ { usage = 1 } /^[[:space:]]+list[[:space:]]/ { list = 1 }
       END { exit !(usage && list) }' "$work/cabal/help.txt"
  env -i "$executable" run --help | tee "$work/cabal/run-help.txt"
  tr -s '[:space:]' ' ' < "$work/cabal/run-help.txt" | grep -F 'ignores its value and signs out its own session'
  env -i "$executable" list | tee "$work/cabal/list.txt"
)

printf '\nRelease verification passed. Staged executable is in %s/cabal/bin\n' "$work"
