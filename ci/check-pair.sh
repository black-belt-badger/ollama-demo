#!/usr/bin/env bash
set -euo pipefail
IFS=$'\n\t'

# Read Stack's actual dependency graph on stdin. The two reviewed sources
# stay independent of lock regeneration, even for same-version changes.
script_dir=$(dirname -- "${BASH_SOURCE[0]}")
source_kind=git
case ${1-} in
  '') expected=$(cat -- "$script_dir/expected-pair.txt") ;;
  --hackage)
    source_kind=hackage
    expected=$(jq -er '
      .libraries | to_entries | sort_by(.key)[]
      | [.key, .value.version, ("https://hackage.haskell.org/package/" + .key + "-" + .value.version), "hackage"]
      | join(" ")
    ' "$script_dir/archive-inputs.json")
    ;;
  *) printf 'Expected --hackage or no argument.\n' >&2; exit 2 ;;
esac
resolved=$(jq -er --arg source_kind "$source_kind" '
  map(select(.name == "ollama-api" or .name == "ollama-client"))
  | sort_by(.name)[]
  | if $source_kind == "hackage" and .location.type == "hackage" then
      [.name, .version, .location.url, "hackage"] | join(" ")
    elif $source_kind == "hackage" then
      error("Expected a Hackage source for " + .name)
    elif .location.type == "git" and .location.subdir == "" then
      [.name, .version, .location.url, .location.commit] | join(" ")
    else error("Expected a Git root for " + .name) end
')
if ! diff -u -- <(printf '%s\n' "$expected") - <<< "$resolved" >&2; then
  printf 'Resolved Ollama dependencies differ from the reviewed pair.\n' >&2
  exit 1
fi

# Compare the registrations used by the archive build, including the
# transitive API edge. A version match alone cannot distinguish GHC units.
dependency() {
  ghc-pkg field "$1" depends --simple-output | tr ' ' '\n' | grep "^$2-"
}

while IFS=' ' read -r name version url source; do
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
  printf '%s %s %s %s %s\n' "$name" "$version" "$url" "$source" "$unit"
done <<< "$resolved"
