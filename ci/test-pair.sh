#!/usr/bin/env bash
set -euo pipefail
IFS=$'\n\t'

cd -- "$(dirname -- "${BASH_SOURCE[0]}")"
# Keep versions unchanged in the negative cases.
graph=$(jq -Rn '[inputs | split(" ") |
  {name: .[0], version: .[1], location: {type:"git", subdir:"", url: .[2], commit: .[3]}}]' < expected-pair.txt)
unset client_api
export api_unit client_unit
api_unit=$(jq -r '.[0] | .name + "-" + .version + "-fixture"' <<< "$graph")
client_unit=$(jq -r '.[1] | .name + "-" + .version + "-fixture"' <<< "$graph")

ghc-pkg() {
  case "$2 $3" in
    "z-ollama-demo-z-demo-workflows depends") echo "base-4.20 $api_unit $client_unit" ;;
    "ollama-client depends") echo "base-4.20 ${client_api:-$api_unit}" ;;
    "ollama-client id") echo "$client_unit" ;;
    "ollama-api id") echo "$api_unit" ;;
    *) return 1 ;;
  esac
}
export -f ghc-pkg

reject() {
  local output
  if output=$(bash check-pair.sh <<< "$1" 2>&1) || [[ $output != *"$2"* ]]; then
    printf 'Expected rejection containing %s, got %s\n' "$2" "$output" >&2
    exit 1
  fi
}

bash check-pair.sh <<< "$graph" >/dev/null
mismatch='Resolved Ollama dependencies differ from the reviewed pair.'
reject "$(jq '.[1].location.commit = ("0" * 40)' <<< "$graph")" "$mismatch"
reject "$(jq 'del(.[0])' <<< "$graph")" "$mismatch"
reject "$(jq '. + [.[0]]' <<< "$graph")" "$mismatch"
reject "$(jq '.[0].location.type = "hackage"' <<< "$graph")" 'Expected a Git root'
export client_api="$api_unit-stale"
reject "$graph" 'Client and Demo use different API units'
unset client_api
hackage_graph=$(jq 'map(.location = {type: "hackage",
  url: ("https://hackage.haskell.org/package/" + .name + "-" + .version)})' <<< "$graph")
bash check-pair.sh --hackage <<< "$hackage_graph" >/dev/null
if output=$(bash check-pair.sh --hackage <<< "$graph" 2>&1) || [[ $output != *'Expected a Hackage source'* ]]; then
  printf 'Expected rejection of a same-version Git source in the Hackage plan, got %s\n' "$output" >&2
  exit 1
fi
printf 'Dependency pair fixtures passed.\n'
