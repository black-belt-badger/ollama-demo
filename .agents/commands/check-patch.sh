#!/usr/bin/env bash
set -euo pipefail
IFS=$'\n\t'

if (( $# > 0 )) && [[ $1 != --verify ]]; then
  printf 'Usage: bash .agents/commands/check-patch.sh [--verify [verifier toolchain options...]]\n' >&2
  exit 2
fi

script_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
repo_root=$(git -C "$script_dir" rev-parse --show-toplevel)
cd -- "$repo_root"

git diff --check
git diff --cached --check

if [[ ${1-} == --verify ]]; then
  shift
  bash ci/verify.sh "$@"
fi
