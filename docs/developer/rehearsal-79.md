# Workflow list release rehearsal · 2026-12-29

[Demo #79](https://github.com/black-belt-badger/ollama-demo/issues/79)
needs a release decision. Hackage listed only [Demo 0.1.0.0](https://hackage.haskell.org/package/ollama-demo.json),
[API 0.1.3.0](https://hackage.haskell.org/package/ollama-api.json) and
[Client 0.1.0.0](https://hackage.haskell.org/package/ollama-client.json).
The installed release rejected the filter. **0.1.1.0** is a proposed minor
increment for an additive CLI option. The maintainer still needs to decide
whether to publish these bytes. No tag or upload was made.

## Installed results

Both executables ran outside the sources with an empty environment. These
commands only list workflows. They need no Ollama service or credentials.

| Command | Hackage 0.1.0.0 | Candidate 0.1.1.0 |
| --- | --- | --- |
| `ollama-demo list --target cloud` | Exit 1, no rows | Exit 0, Cloud (11) |
| `ollama-demo list --target local` | Exit 1, no rows | Exit 0, full (28) |
| `ollama-demo list` | Exit 0, full (28) | Exit 0, identical bytes |

Both release errors reported an invalid option `--target` on stderr with
empty stdout. The candidate rejected `list --target remote` with exit 1,
empty stdout and `expected local or cloud` on stderr.

Expected and observed IDs in [workflow table](../user/workflows.md) order,
including workflows that require opt-ins, were as follows.

**Cloud**

```text
catalogue chat generate streaming thinking stream-tools decision usage
balance web-search web-fetch
```

**Full and local**

```text
readiness catalogue show running residency chat generate native-inference
structured streaming thinking stream-tools tool-loop embeddings embed-runner
decision pull scratch-models blobs push usage balance me web-search web-fetch
recommendations signout disconnect
```

## Recover the exact candidate

Use a clean checkout of the #79 proposal containing this record, based on
[`46d8491`](https://github.com/black-belt-badger/ollama-demo/commit/46d8491925c5531cb4a01d626958082cc4173e0e).
The packaged changes are the version in `package.yaml` and the generated
Cabal file, the changelog heading and the candidate filenames in the Chat
walkthrough and verification guide. This receipt stays outside the sdist.

Run the blocks in order in Bash on Linux with GHC 9.10.3, cabal-install
3.16.1.0, Stack 3.11.1, jq, curl and GNU tools. Use a writable, executable
temporary directory outside the checkout. Run the first block from the
historical proposal checkout to recreate the retained archive at
`$work/ollama-demo-0.1.1.0.tar.gz` and check its SHA-256. Keep that file. Any
digest change needs a fresh rehearsal.

Set `checker_repo` to an absolute path to a separate, current Demo checkout
that contains `ci/check-archive-provenance.sh`. The current checkout supplies
the verifier for both historical archives.

```bash
set -euo pipefail
unset GHC_PACKAGE_PATH OLLAMA_API_KEY
export GHC_ENVIRONMENT=-
checker_repo=/absolute/path/to/current/ollama-demo
work=$(mktemp -d)
work=$(realpath "$work")
echo "$work"
cabal sdist --ignore-project --builddir="$work/dist" -o "$work"
cd "$work"
echo '9d4a61a8e4bb2dfdb25c0e6df040dd5c791ad05476bca5f6fbb5e8ed4add7abb  ollama-demo-0.1.1.0.tar.gz' | sha256sum -c -
```

## Build and verify both installations

Start with a secure Hackage cache prepared by `cabal update`. Adjust `cache`
for a custom remote repository cache. Cabal can fetch missing packages.
Use separate extracted projects and one fresh store. Copy the executable
identified by each checked build plan to its own installation directory.

```bash
cache=$(realpath "${CABAL_DIR:-$HOME/.cabal}/packages")
cat > cabal.config <<EOF
repository hackage.haskell.org
  url: https://hackage.haskell.org/
  secure: True
remote-repo-cache: $cache
store-dir: $work/store
EOF
curl -fsSLO https://hackage.haskell.org/package/ollama-demo-0.1.0.0/ollama-demo-0.1.0.0.tar.gz
echo '452a7b1065d52a97fdc52d9766026f4f6ee05dcb71dc7b10cbc61e930cf91def  ollama-demo-0.1.0.0.tar.gz' | sha256sum -c -
for version in 0.1.0.0 0.1.1.0; do
  mkdir "$version"
  tar -xzf "ollama-demo-$version.tar.gz" -C "$version"
  cat > "$version/cabal.project" <<EOF
packages: ollama-demo-$version/
index-state: 2026-12-23T16:31:37Z
active-repositories: hackage.haskell.org:override
constraints: ollama-api == 0.1.3.0, ollama-client == 0.1.0.0
optimization: False
write-ghc-environment-files: never
EOF
  (cd "$version" && cabal --config-file="$work/cabal.config" build -j4 --enable-tests exe:ollama-demo test:spec)
done
# Use the checker from the current Demo checkout and jq to read its evidence.
for version in 0.1.0.0 0.1.1.0; do
  bash "$checker_repo/ci/check-archive-provenance.sh" --inspect \
    "$work/$version" "$work/store" "$cache" "$work/$version/ollama-demo-$version" \
    > "$work/$version/provenance.json"
  jq -r --arg version "$version" '.observed[] | [$version, .unit, .sha256] | @tsv' \
    "$work/$version/provenance.json"
  mkdir "$work/$version/bin"
  cp -- "$(jq -r '.cli' "$work/$version/provenance.json")" "$work/$version/bin/ollama-demo"
done
```

Both `dist-newstyle/cache/plan.json` files selected the same secure Hackage
`repo-tar` units. The [provenance checks](../../ci/check-archive-provenance.sh)
verified the CLI → workflows and Client, workflows → API and Client, and
Client → same API edges. Both installed `cabal-hash.txt` receipts matched
the plans. The archives and revision-zero descriptors matched the
[release pins](../../ci/archive-inputs.json). Stack's Git pins apply to
the separate checkout verification.

| Installed unit | Hackage archive SHA-256 |
| --- | --- |
| `ollama-api-0.1.3.0-c2e9a9d62deeb3715a3e7ec91b107338c7a76793eb94c4abe751d86a578edc92` | `82e4d4c321d8182dc9939a942cbc789d85537b2bc19a8bd97284ede10ac62ac4` |
| `ollama-client-0.1.0.0-b19522b94a4ced03282b94d11ad080cfcdc2c446f15202d039da7ab1629e3069` | `edac0535f44b612b598120916f911c9de9d4bbbf6c1ad810a0856437e94272dd` |

## Replay the comparison

Check the complete descriptions as well as the ordered IDs. Every current
workflow supports local. Only the rows marked for Cloud should survive
the Cloud filter.

```bash
for version in 0.1.0.0 0.1.1.0; do
  cli="$work/$version/bin/ollama-demo"
  env -i "$cli" list > "$version/all"
  for target in cloud local; do
    status=0
    env -i "$cli" list --target "$target" > "$version/$target" 2> "$version/$target.err" || status=$?
    if [[ $version == 0.1.0.0 ]]; then
      test "$status" = 1
      test ! -s "$version/$target"
      grep -F -- "--target" "$version/$target.err"
    else
      test "$status" = 0
      test ! -s "$version/$target.err"
    fi
  done
done
cmp 0.1.0.0/all 0.1.1.0/all
cmp 0.1.1.0/all 0.1.1.0/local
grep -F '; cloud' 0.1.0.0/all | cmp - 0.1.1.0/cloud
sha256sum -c <<'EOF'
99c113376f4fe4799cb1c7c974c41faa12d3f1610605a2d19959046e7de88da7  0.1.1.0/all
cf92739643151afe6de528e2ad3f3b7886dd7697d06238f57d2ce496bb2b74c8  0.1.1.0/cloud
EOF
```
