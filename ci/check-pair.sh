#!/usr/bin/env bash
set -euo pipefail
IFS=$'\n\t'

# Read Stack's actual dependency graph on stdin. The two reviewed sources
# stay independent of lock regeneration, even for same-version changes.
expected=$(dirname -- "${BASH_SOURCE[0]}")/expected-pair.txt
resolved=$(jq -er '
  map(select(.name == "ollama-api" or .name == "ollama-client"))
  | sort_by(.name)[]
  | if .location.type == "git" and .location.subdir == "" then
      [.name, .version, .location.url, .location.commit] | join(" ")
    else error("Expected a Git root for " + .name) end
')
if ! diff -u -- "$expected" - <<< "$resolved" >&2; then
  printf 'Resolved Ollama dependencies differ from the reviewed pair.\n' >&2
  exit 1
fi

# Compare the registrations used by the archive build, including the
# transitive API edge. A version match alone cannot distinguish GHC units.
dependency() {
  ghc-pkg field "$1" depends --simple-output | tr ' ' '\n' | grep "^$2-"
}

while IFS=' ' read -r name version url commit; do
  unit=$(ghc-pkg field "$name" id --simple-output)
  if [[ $unit != "$name-$version-"* || $unit == *[[:space:]]* ||
        $(dependency z-ollama-demo-z-demo-workflows "$name") != "$unit" ]]; then
    printf 'Expected demo-workflows to use exactly one registered %s-%s, found %s.\n' "$name" "$version" "$unit" >&2
    exit 1
  fi
  if [[ $name == ollama-api && $(dependency ollama-client ollama-api) != "$unit" ]]; then
    printf 'Client and Demo use different API units. Expected %s.\n' "$unit" >&2
    exit 1
  fi
  printf '%s %s %s %s %s\n' "$name" "$version" "$url" "$commit" "$unit"
done <<< "$resolved"
