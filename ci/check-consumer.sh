#!/usr/bin/env bash
set -euo pipefail
IFS=$'\n\t'

if (( $# != 4 )); then
  printf 'Usage: bash ci/check-consumer.sh DEMO_DIR API_DIR CLIENT_DIR INSTALLED_CLI\n' >&2
  exit 2
fi

root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
demo=$(realpath -e -- "$1")
api=$(realpath -e -- "$2")
client=$(realpath -e -- "$3")
cli=$(realpath -e -- "$4")
test -x "$cli"

work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
cd -- "$work"
unset GHC_PACKAGE_PATH
export GHC_ENVIRONMENT=-
printf 'packages: . "%s" "%s" "%s"\n' "$demo" "$api" "$client" > cabal.project

manifest() {
  cat > catalogue-consumer.cabal <<CABAL
cabal-version: 3.0
name: catalogue-consumer
version: 0.1.0.0
build-type: Simple
executable catalogue-consumer
  main-is: Main.hs
  build-depends: base, process$1
  default-language: Haskell2010
CABAL
}

build=(cabal build --offline exe:catalogue-consumer)
manifest ""
cp -- "$root/consumer/Main.hs" Main.hs
"${build[@]}"
caller=$(cabal list-bin exe:catalogue-consumer)
env -i PATH="$(dirname -- "$cli")" "$caller" > caller.txt
env -i "$cli" list > cli.txt
diff -u -- cli.txt caller.txt
awk 'NF { print $1 }' caller.txt > identifiers.txt
test "$(wc -l < identifiers.txt)" -eq 28
test "$(LC_ALL=C sort -u identifiers.txt | wc -l)" -eq 28
printf 'External caller matched all 28 installed CLI workflow identifiers.\n'

reject() {
  local expected=$1
  shift
  if "${build[@]}" "$@" > build.log 2>&1 || ! grep -Eq -- "$expected" build.log; then
    cat build.log >&2
    printf 'Expected the external build to report %s\n' "$expected" >&2
    exit 1
  fi
  grep -E -- "$expected" build.log
}

# One compiler failure per import, with the same package that built above.
for module in Exchange Inference Models Runner Services Workflows; do
  sed "2a import Demo.$module ()" "$root/consumer/Main.hs" > Main.hs
  reject "Could not (find|load) module .Demo[.]$module."
done

# The external caller cannot make the imports available through build-depends.
manifest ", ollama-demo"
reject "does not contain library, which is required by catalogue-consumer" --dry-run
manifest ", ollama-demo:demo-workflows"
reject "library 'demo-workflows' is private, but it is required by catalogue-consumer" --dry-run
