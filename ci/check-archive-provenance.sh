#!/usr/bin/env bash
set -euo pipefail

tool_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
compiler=$(ghc --numeric-version)
plan=(--stack-yaml "$tool_dir/archive-provenance/stack.yaml" --compiler "ghc-$compiler"
      --system-ghc --no-install-ghc --lock-file error-on-write)
db=$(stack "${plan[@]}" path --snapshot-pkg-db)
if ! ghc-pkg --package-db="$db" latest cabal-origin >/dev/null 2>&1; then
  stack "${plan[@]}" build --no-copy-bins cabal-origin
fi

exec stack "${plan[@]}" exec -- runghc -package=cabal-origin -package=archive-inventory \
  -package=aeson -Wall -Wcompat -Werror "$tool_dir/ArchiveProvenance.hs" "$tool_dir" "$@"
