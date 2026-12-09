#!/usr/bin/env bash
set -euo pipefail
IFS=$'\n\t'

cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.."
root=$(pwd -P)
export GHC_ENVIRONMENT=-
unset GHC_PACKAGE_PATH STACK_WORK STACK_YAML OLLAMA_API_KEY
for variable in "${!HSPEC_@}"; do
  unset -v "$variable"
done

stack_options=()
while (( $# > 0 )); do
  case $1 in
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
    *)
      printf 'Unsupported verifier argument: %s\n' "$1" >&2
      exit 2
      ;;
  esac
  shift
done

stack_project() {
  STACK_CONFIG="$work/stack-config.yaml" STACK_GLOBAL_CONFIG="$work/stack-config.yaml" \
    stack "${stack_options[@]}" --stack-yaml "$PWD/stack.yaml" --lock-file error-on-write "$@"
}

run_tests() {
  stack_project test ollama-demo \
    --run-tests --rerun-tests --no-copy-bins --test-arguments=--ignore-dot-hspec
}

output=${OLLAMA_DEMO_VERIFY_OUTPUT:-$root/.stack-work}
mkdir -p -- "$output"
work=$(mktemp -d -- "$(realpath -- "$output")/release.XXXXXXXX")
printf 'Release evidence at %s\n' "$work"
# Isolate Stack settings while keeping the configured root and dependency cache.
printf '{}\n' > "$work/stack-config.yaml"

if [[ $(hpack --numeric-version) != 0.39.6 ]]; then
  printf 'Hpack 0.39.6 is required to verify the generated Cabal file.\n' >&2
  exit 1
fi
# Regenerate without editing the checkout, before Stack can run Hpack.
hpack --force . - > "$work/ollama-demo.cabal"
diff -u -- ollama-demo.cabal "$work/ollama-demo.cabal"
cabal check

run_tests

mkdir -- "$work/cabal" "$work/stack"
cabal sdist --ignore-project --builddir="$work/cabal-dist" --output-directory="$work/cabal"
stack_project sdist --tar-dir "$work/stack"

verify_archive() (
  local prefix archive unpacked source file unexpected_dirs
  local -a archives=("$1"/ollama-demo-*.tar.gz)
  if [[ ${#archives[@]} != 1 || ! -f ${archives[0]} ]]; then
    printf 'Expected one source distribution in %s\n' "$1" >&2
    exit 1
  fi
  archive=${archives[0]}
  prefix=$(basename -- "$archive" .tar.gz)
  printf '\nVerifying %s\n' "$archive"
  sha256sum -- "$archive"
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
verify_archive "$work/stack"

# Both extracted trees match the same tracked inputs.
(
  cd -- "$work/cabal/unpacked"/ollama-demo-*
  cabal check
  bash ci/check-doc-links.sh
  run_tests
  install_root=$(stack_project path --local-install-root)
  mkdir -- "$work/cabal/bin"
  executable="$work/cabal/bin/ollama-demo"
  install -m 755 -- "$install_root/bin/ollama-demo" "$executable"

  # Run from outside the source tree and use a threaded-only RTS flag.
  cd -- "$work/cabal/bin"
  env -i "$executable" --help +RTS -N2 -RTS | tee "$work/cabal/help.txt"
  awk '/^Usage:/ { usage = 1 } /^[[:space:]]+list[[:space:]]/ { list = 1 }
       END { exit !(usage && list) }' "$work/cabal/help.txt"
  env -i "$executable" list | tee "$work/cabal/list.txt"
  awk '/^readiness / { readiness = 1 } /^structured / { structured = 1 }
       END { exit !(readiness && structured) }' "$work/cabal/list.txt"
)

printf '\nRelease verification passed. Staged executable is in %s/cabal/bin\n' "$work"
