#!/usr/bin/env bash
set -euo pipefail
IFS=$'\n\t'

root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)
exec stack "$@" --stack-yaml "$root/stack.yaml" --lock-file error-on-write \
  runghc --package network-uri --package tagsoup -- "$root/ci/CheckDocLinks.hs"
