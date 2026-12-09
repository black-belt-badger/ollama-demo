#!/usr/bin/env bash
set -euo pipefail

checker=$(realpath -- "$(dirname -- "${BASH_SOURCE[0]}")/check-doc-links.sh")
fixture=$(mktemp -d)
trap 'rm -rf -- "$fixture"' EXIT

cd -- "$fixture"
mkdir ci
printf 'README.md\nother.md\n' > ci/sdist-files.txt
printf '# A real heading\n' > other.md
cat > README.md <<'MD'
See [instructions](
  other.md#a-real-heading
).

See <a href="other.md#a-real-heading">inline HTML</a>.

<div>
<a href="other.md#a-real-heading">block HTML</a>
</div>

```markdown
[Example](missing.md)
<a href="missing.md">example</a>
```
MD
bash "$checker"

reject() {
  local expected=$1
  if bash "$checker" > result 2>&1 || ! grep -Fq -- "$expected" result; then
    cat result >&2
    printf 'Expected the checker to reject %s\n' "$expected" >&2
    exit 1
  fi
}

cp README.md original
sed 's/  other.md#a-real-heading/  missing.md/' original > README.md
reject 'missing package link target missing.md'
sed 's/  other.md#a-real-heading/  other.md#missing/' original > README.md
reject 'missing heading for other.md#missing'
sed 's@other.md#a-real-heading">inline@missing.md">inline@' original > README.md
reject 'missing package link target missing.md'
sed 's@other.md#a-real-heading">block@missing.md">block@' original > README.md
reject 'missing package link target missing.md'
printf 'Documentation link fixtures passed.\n'
