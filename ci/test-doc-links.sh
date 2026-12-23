#!/usr/bin/env bash
set -euo pipefail
IFS=$'\n\t'

check_package=
if [[ ${1-} == --with-package ]]; then
  check_package=$PWD
  shift
fi

root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)
mkdir -p -- "$root/.stack-work"
fixture=$(mktemp -d -- "$root/.stack-work/doc-links.XXXXXXXX")
trap 'rm -rf -- "$fixture"' EXIT
checker="$fixture/check-doc-links"
bash "$root/ci/check-doc-links.sh" --compile "$checker" "$@"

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
"$checker"

reject() {
  local expected=$1
  if "$checker" > result 2>&1 || ! grep -Fq -- "$expected" result; then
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
sed 's/HREF="#CaseSensitive"/HREF="missing.md"/' original > README.md
reject 'missing package link target missing.md'
sed 's/diagram\.svg/missing.svg/' original > README.md
reject 'missing package link target missing.svg'
printf 'Documentation link fixtures passed.\n'

haddock="$fixture/ollama-demo-0.1.0.0-docs"
component="$haddock/ollama-demo"
mkdir -p -- "$component/src" "$haddock/docs/user" "$haddock/app"
touch "$component/doc-index.html" "$haddock/app/Main.hs"
printf '[Walkthrough](docs/user/chat-walkthrough.md#follow-the-source)\n' > "$haddock/README.md"
cat > "$haddock/docs/user/chat-walkthrough.md" <<'MD'
# Follow the source

See the [CLI entry point](../../app/Main.hs).
MD
page="$component/Main.html"
cat > "$page" <<'HTML'
<a href="/package/ollama-demo-0.1.0.0">Contents</a>
<a href="doc-index.html">Index</a>
<a href="src/Main.html">Source</a>
<a href="src/Main.html#main">Source for main</a>
<a href="/package/base-4.20.2.0/docs/Prelude.html#t:IO">Dependency docs</a>
HTML
printf '<p id="main">Source for main</p>\n' > "$component/src/Main.html"
"$checker" --check-haddock "$haddock"

reject_haddock() {
  local expected=$1
  if "$checker" --check-haddock "$haddock" > result 2>&1 || ! grep -Fq -- "$expected" result; then
    cat result >&2
    printf 'Expected the Haddock checker to reject %s\n' "$expected" >&2
    exit 1
  fi
}

cp -- "$page" original-haddock
sed 's@/package/ollama-demo-0.1.0.0@/package/wrong-package@' original-haddock > "$page"
reject_haddock "missing Contents link"
cp -- original-haddock "$page"
printf '<p id="missing">Wrong source anchor</p>\n' > "$component/src/Main.html"
reject_haddock "missing heading for src/Main.html#main"
printf '<p id="main">Source for main</p>\n' > "$component/src/Main.html"
printf '<a href="file:///tmp/Prelude.html">Machine-local link</a>\n' >> "$page"
reject_haddock "machine-local Haddock link"
cp -- original-haddock "$page"
mv -- "$haddock/app/Main.hs" "$fixture/Main.hs"
reject_haddock "chat-walkthrough.md: missing package link target ../../app/Main.hs"
mv -- "$fixture/Main.hs" "$haddock/app/Main.hs"
touch "$component/src/Demo-Runner.html"
reject_haddock "Unexpected private workflow page"
printf 'Haddock link fixtures passed.\n'

if [[ -n $check_package ]]; then
  cd -- "$check_package"
  "$checker"
fi
