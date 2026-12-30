#!/usr/bin/env bash
set -euo pipefail
IFS=$'\n\t'

root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)
executable=
checker_args=()
if [[ ${1-} == --compile ]]; then
  executable=$2
  shift 2
elif [[ ${1-} == --check-haddock || ${1-} == --prepare-haddock ]]; then
  checker_args=("$1" "$2")
  shift 2
fi

stack_plan=stack.yaml
if [[ ${1-} == --lts-25.3 ]]; then
  stack_plan=stack-lts-25.3.yaml
  shift
fi
stack_project=(stack "$@" --stack-yaml "$root/$stack_plan" --lock-file error-on-write)
packages=(-package=network-uri -package=tagsoup "-i$root/ci/support")
# Use the restored package database directly when both libraries are present.
# Resolving build targets can load the Hackage index even for installed libraries.
if ! "${stack_project[@]}" exec -- bash -c '
  ghc-pkg latest network-uri >/dev/null && ghc-pkg latest tagsoup >/dev/null
'; then
  "${stack_project[@]}" build --no-copy-bins network-uri tagsoup
fi
if [[ -z $executable ]]; then
  exec "${stack_project[@]}" exec runghc -- "${packages[@]}" -- "$root/ci/CheckDocLinks.hs" "${checker_args[@]}"
fi

"${stack_project[@]}" exec ghc -- "${packages[@]}" -outputdir "$(dirname -- "$executable")" \
  -o "$executable" "$root/ci/CheckDocLinks.hs"
