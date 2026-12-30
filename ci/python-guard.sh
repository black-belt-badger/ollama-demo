#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.."
root=$(pwd -P)

if [[ $# != 2 || ! -f $1 || ! -f $2 ]]; then
  printf '%s\n' 'Usage: bash ci/python-guard.sh CABAL_SDIST STACK_SDIST (absolute paths)' >&2
  exit 2
fi

base=${PYTHON_GUARD_BASE:-}
if [[ -z $base ]]; then
  if [[ ${GITHUB_ACTIONS:-} == true ]]; then
    printf '%s\n' 'Expected PYTHON_GUARD_BASE to identify the comparison commit' >&2
    exit 1
  fi
  base=$(git --no-replace-objects rev-parse HEAD)
fi

# Bootstrap only against the reviewed pre-guard main revision and empty policy.
if [[ $base == 5d952f5ba1e88991d8dcca4e3c2bd9824780b321 ]]; then
  git --no-replace-objects cat-file -e "$base^{commit}"
  blob=$(git --no-replace-objects rev-parse --verify :.python-guard.jsonl)
  if [[ $blob != 98630340a9977cbe14087ffae0882685c7f7ec1a ]]; then
    printf '%s\n' 'Initial Python policy differs from the reviewed empty baseline' >&2
    exit 1
  fi
  mode=(validate "$root")
else
  mode=(check "$root" "$base")
fi

plan=(--stack-yaml ci/python-guard/stack.yaml --system-ghc --no-install-ghc --lock-file error-on-write)
snapshot=$(stack "${plan[@]}" path --snapshot-install-root)
guard="$snapshot/bin/python-guard"
if [[ ! -x $guard ]]; then
  stack "${plan[@]}" build --no-copy-bins python-guard >&2
fi
printf 'Checking Python inventory against %s\n' "$base" >&2
"$guard" "${mode[@]}" --archive cabal "$1" --archive stack "$2"
