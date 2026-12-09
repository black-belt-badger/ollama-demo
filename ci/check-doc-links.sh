#!/usr/bin/env bash
set -euo pipefail
IFS=$'\n\t'

# The shipped Markdown uses fenced code, inline links and ATX headings.
# Check relative destinations and heading fragments without network access.
root=$(pwd -P)
while IFS= read -r doc; do
  [[ $doc == *.md ]] || continue
  targets=$(awk '
    /^ *(~~~|\x60\x60\x60)/ { fenced = !fenced; next }
    fenced { next }
    {
      while (match($0, /\]\([^)]+\)/)) {
        target = substr($0, RSTART + 2, RLENGTH - 3)
        sub(/[[:space:]].*$/, "", target)
        print target
        $0 = substr($0, RSTART + RLENGTH)
      }
    }
  ' "$doc")
  [[ -n $targets ]] || continue
  while IFS= read -r target; do
    [[ $target =~ ^([[:alpha:]][[:alnum:]+.-]*:|//) ]] && continue
    path=${target%%#*}
    if [[ -z $path ]]; then
      path=$doc
    else
      path="$(dirname -- "$doc")/$path"
    fi
    if ! resolved=$(realpath -e -- "$path" 2>/dev/null) || [[ $resolved != "$root/"* ]]; then
      printf '%s: missing package link target %s\n' "$doc" "$target" >&2
      exit 1
    fi
    if [[ $target == *'#'* ]] && ! awk -v fragment="${target#*#}" '
      /^ *(~~~|\x60\x60\x60)/ { fenced = !fenced; next }
      !fenced && /^#{1,6}[[:space:]]/ {
        sub(/^#+[[:space:]]+/, "")
        sub(/[[:space:]]+$/, "")
        heading = tolower($0)
        gsub(/[^[:alnum:] _-]/, "", heading)
        gsub(/ /, "-", heading)
        count = seen[heading]++
        if (count) heading = heading "-" count
        if (heading == fragment) found = 1
      }
      END { exit !found }
    ' "$resolved"; then
      printf '%s: missing heading for %s\n' "$doc" "$target" >&2
      exit 1
    fi
  done <<< "$targets"
done < ci/sdist-files.txt
