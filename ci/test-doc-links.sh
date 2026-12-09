#!/usr/bin/env bash
set -euo pipefail
IFS=$'\n\t'

checker=$(realpath -- "$(dirname -- "${BASH_SOURCE[0]}")/check-doc-links.sh")
fixture=$(mktemp -d)
trap 'rm -rf -- "$fixture"' EXIT

cd -- "$fixture"
mkdir ci
printf 'README.md\nother.md\n' > ci/sdist-files.txt
printf '# A real heading\n' > other.md
printf '# An encoded heading\n' > 'other guide.md'
printf '<svg xmlns="http://www.w3.org/2000/svg"/>\n' > diagram.svg
cat > README.md <<'MD'
See [instructions](
  other.md#a-real-heading
).

See <a href="other.md#a-real-heading">inline HTML</a>.

<div>
<a href="other.md#a-real-heading">block HTML</a>
</div>

<A ID="CaseSensitive"></A><A HREF="#CaseSensitive">uppercase HTML</A>

[Encoded destination](other%20guide.md#%61n-encoded-heading)

![Diagram](diagram.svg)

```markdown
[Example](missing.md)
<a href="missing.md">example</a>
```
MD
bash "$checker" "$@"

reject() {
  local expected=$1
  shift
  if bash "$checker" "$@" > result 2>&1 || ! grep -Fq -- "$expected" result; then
    cat result >&2
    printf 'Expected the checker to reject %s\n' "$expected" >&2
    exit 1
  fi
}

cp README.md original
sed 's/  other.md#a-real-heading/  missing.md/' original > README.md
reject 'missing package link target missing.md' "$@"
sed 's/  other.md#a-real-heading/  other.md#missing/' original > README.md
reject 'missing heading for other.md#missing' "$@"
sed 's@other.md#a-real-heading">inline@missing.md">inline@' original > README.md
reject 'missing package link target missing.md' "$@"
sed 's@other.md#a-real-heading">block@missing.md">block@' original > README.md
reject 'missing package link target missing.md' "$@"
sed 's/HREF="#CaseSensitive"/HREF="missing.md"/' original > README.md
reject 'missing package link target missing.md' "$@"
sed 's/diagram\.svg/missing.svg/' original > README.md
reject 'missing package link target missing.svg' "$@"
printf 'Documentation link fixtures passed.\n'
