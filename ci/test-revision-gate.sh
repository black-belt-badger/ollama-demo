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

reject_hidden_edit() {
  local flag=$1 file=$2
  shift 2
  git update-index "--$flag" -- "$file"
  printf 'hidden edit\n' >> "$file"
  # Reproduce the false clean reading before exercising the verifier.
  test -z "$(git status --porcelain --untracked-files=all)"
  local result=0
  EXPECTED_SHA="$revision" OLLAMA_DEMO_VERIFY_OUTPUT="$fixture/evidence" \
    bash ci/verify.sh "$@" > "$fixture/output" 2>&1 || result=$?
  if [[ $result != 1 || -e $fixture/evidence ]] \
    || ! grep -Fxq -- "Tracked files differ from revision $revision." "$fixture/output" \
    || ! grep -Fxq -- $'M\t'"$file" "$fixture/output"; then
    cat -- "$fixture/output" >&2
    printf 'Expected the revision gate to reject %s hidden by %s.\n' "$file" "$flag" >&2
    exit 1
  fi
  test -z "$(git status --porcelain --untracked-files=all)"
  test "$(git ls-files --stage)" = "$before_index"
  git show "HEAD:$file" > "$file"
  git update-index "--no-$flag" -- "$file"
}

reject_hidden_edit assume-unchanged README.md
reject_hidden_edit skip-worktree app/Main.hs
reject_hidden_edit assume-unchanged README.md --candidate "$fixture/candidate.tar.gz"
reject_hidden_edit skip-worktree app/Main.hs --candidate "$fixture/candidate.tar.gz"
printf 'Revision gate fixtures passed.\n'
