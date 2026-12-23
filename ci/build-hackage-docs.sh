#!/usr/bin/env bash
set -euo pipefail
IFS=$'\n\t'

if (( $# != 1 )); then
  printf 'Usage: bash ci/build-hackage-docs.sh OUTPUT_DIRECTORY\n' >&2
  exit 2
fi
root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)
mkdir -p -- "$1"
output=$(cd -- "$1" && pwd -P)
work=$(mktemp -d -- "$output/.demo-docs.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT

# Cabal renders these install directories in the linked Paths source page.
# They are documentation build settings and do not install anything there.
cabal haddock --offline --disable-documentation --haddock-for-hackage \
  --builddir="$work/build" --prefix=/usr/local --bindir=/usr/local/bin \
  --libdir=/usr/local/lib --dynlibdir=/usr/local/lib --datadir=/usr/local/share \
  --libexecdir=/usr/local/libexec --sysconfdir=/usr/local/etc ollama-demo:exe:ollama-demo
shopt -s nullglob
archives=("$work/build"/ollama-demo-*-docs.tar.gz)
if (( ${#archives[@]} != 1 )); then
  printf 'Expected one executable documentation archive.\n' >&2
  exit 1
fi
name=${archives[0]##*/}
tar -xzf "${archives[0]}" -C "$work"
bash "$root/ci/check-doc-links.sh" --prepare-haddock "$work/${name%.tar.gz}"
tar --format=ustar --sort=name --mtime=@0 --owner=0 --group=0 --numeric-owner \
  --mode=u=rwX,go=rX -czf "$work/$name" -C "$work" "${name%.tar.gz}"
mv -- "$work/$name" "$output/$name"
sha256sum -- "$output/$name"
