#!/usr/bin/env bash
set -euo pipefail
IFS=$'\n\t'

verifier=$(realpath -- "$(dirname -- "${BASH_SOURCE[0]}")/verify.sh")
fixture=$(mktemp -d)
trap 'rm -rf -- "$fixture"' EXIT

mkdir -- "$fixture/checkout"
cd -- "$fixture/checkout"
git init --quiet
mkdir -- app ci
cp -- "$verifier" ci/verify.sh
printf 'original help\n' > app/Main.hs
printf 'original documentation\n' > README.md
git add -- app ci README.md
git -c user.name=Fixture -c user.email=fixture@example.invalid \
  -c commit.gpgSign=false -c core.hooksPath=/dev/null commit --quiet -m 'Verifier fixture'
revision=$(git rev-parse HEAD)
before_index=$(git ls-files --stage)
# The gate must reject the checkout before it reads any supplied archive.
printf 'candidate placeholder\n' > "$fixture/candidate.tar.gz"

reject_revision() {
  local expected=$1 diagnostic=$2 result=0
  shift 2
  EXPECTED_SHA="$expected" OLLAMA_DEMO_VERIFY_OUTPUT="$fixture/evidence" \
    bash ci/verify.sh "$@" > "$fixture/output" 2>&1 || result=$?
  if [[ $result != 1 || -e $fixture/evidence ]] \
    || ! grep -Fxq -- "$diagnostic" "$fixture/output"; then
    cat -- "$fixture/output" >&2
    printf 'Expected the revision gate to report %s\n' "$diagnostic" >&2
    exit 1
  fi
}

reject_hidden_edit() {
  local flag=$1 file=$2
  shift 2
  git update-index "--$flag" -- "$file"
  printf 'hidden edit\n' >> "$file"
  # Reproduce the false clean reading before exercising the verifier.
  test -z "$(git status --porcelain --untracked-files=all)"
  reject_revision "$revision" "Tracked files differ from revision $revision." "$@"
  if ! grep -Fxq -- $'M\t'"$file" "$fixture/output"; then
    cat -- "$fixture/output" >&2
    printf 'Expected the revision gate to reject %s hidden by %s.\n' "$file" "$flag" >&2
    exit 1
  fi
  test -z "$(git status --porcelain --untracked-files=all)"
  test "$(git ls-files --stage)" = "$before_index"
  git show "HEAD:$file" > "$file"
  git update-index "--no-$flag" -- "$file"
}

wrong_revision=$(git rev-parse "$revision^{tree}")
reject_revision "$wrong_revision" "Expected revision $wrong_revision, found $revision."
printf 'untracked file\n' > loose.txt
reject_revision "$revision" "Expected a clean checkout for revision $revision." \
  --candidate "$fixture/candidate.tar.gz"
git add -- loose.txt
reject_revision "$revision" "Expected a clean checkout for revision $revision."
git rm --force --quiet -- loose.txt

reject_hidden_edit assume-unchanged README.md
reject_hidden_edit skip-worktree app/Main.hs
reject_hidden_edit assume-unchanged README.md --candidate "$fixture/candidate.tar.gz"
reject_hidden_edit skip-worktree app/Main.hs --candidate "$fixture/candidate.tar.gz"

verify_post_gate_edit() (
  local mode=$1 result=0
  shift
  export FIXTURE_CHECKOUT="$PWD"
  # Intercept the first tool call after the gate and stop at descriptor
  # regeneration once the script proves that it reads the committed input.
  hpack() {
    if [[ $1 == --numeric-version ]]; then
      printf 'post-gate edit\n' >> "$FIXTURE_CHECKOUT/README.md"
      printf '0.39.6\n'
    elif [[ $PWD != "$FIXTURE_CHECKOUT" && $(< README.md) == 'original documentation' ]]; then
      printf 'Hpack read the committed documentation.\n' >&2
      return 42
    else
      printf 'Hpack did not run against the committed snapshot.\n' >&2
      return 1
    fi
  }
  export -f hpack
  EXPECTED_SHA="$revision" OLLAMA_DEMO_VERIFY_OUTPUT="$fixture/$mode" \
    bash ci/verify.sh "$@" > "$fixture/output" 2>&1 || result=$?
  if [[ $result != 42 ]] \
    || ! grep -Fxq 'Hpack read the committed documentation.' "$fixture/output" \
    || ! grep -Fxq 'post-gate edit' README.md; then
    cat -- "$fixture/output" >&2
    printf 'Expected a committed snapshot despite a post-gate edit in %s mode.\n' "$mode" >&2
    exit 1
  fi
  git show HEAD:README.md > README.md
)

verify_post_gate_edit default
verify_post_gate_edit candidate --candidate "$fixture/candidate.tar.gz"
printf 'Revision gate fixtures passed.\n'
