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
printf 'guide.md\nother.md\n' > ci/sdist-files.txt
printf '# A real heading\n' > other.md
printf '# An encoded heading\n' > 'other guide.md'
printf '<svg xmlns="http://www.w3.org/2000/svg"/>\n' > diagram.svg
cat > guide.md <<'MD'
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

printf "README.md\n" >> ci/sdist-files.txt
printf "[Local](other.md)\n" > README.md
reject "Relative file link on Hackage: other.md"
printf "# Demo\n" > README.md

cp guide.md original
sed 's/  other.md#a-real-heading/  missing.md/' original > guide.md
reject 'missing package link target missing.md'
sed 's/  other.md#a-real-heading/  other.md#missing/' original > guide.md
reject 'missing heading for other.md#missing'
sed 's@other.md#a-real-heading">inline@missing.md">inline@' original > guide.md
reject 'missing package link target missing.md'
sed 's@other.md#a-real-heading">block@missing.md">block@' original > guide.md
reject 'missing package link target missing.md'
sed 's/HREF="#CaseSensitive"/HREF="missing.md"/' original > guide.md
reject 'missing package link target missing.md'
sed 's/diagram\.svg/missing.svg/' original > guide.md
reject 'missing package link target missing.svg'
printf 'Documentation link fixtures passed.\n'

haddock="$fixture/ollama-demo-0.1.0.0-docs"
component="$haddock/ollama-demo"
mkdir -p -- "$component/src" "$haddock/docs/user" "$haddock/app"
mkdir -p -- "$haddock/src/Demo"
touch "$haddock/app/Main.hs" "$haddock/src/Demo/"{Exchange,Inference,Models,Runner,Services,Workflows}.hs
printf '<a href="Paths_ollama_demo.html#v:getBinDir">getBinDir</a>\n' > "$component/doc-index.html"
printf '<a id="v:getBinDir" href="src/Paths_ollama_demo.html#getBinDir">Source</a>\n' > "$component/Paths_ollama_demo.html"
paths="$component/src/Paths_ollama_demo.html"
printf '<a id="getBinDir"></a>\n' > "$paths"
printf '<span class="hs-string">&quot;/usr/local/%s&quot;</span>\n' bin lib lib share libexec etc >> "$paths"
printf '[Walkthrough](https://github.com/black-belt-badger/ollama-demo/blob/64a30e1bbf060de5c67357787ed9e50058cf4ebf/docs/user/chat-walkthrough.md#follow-the-source)\n' > "$haddock/README.md"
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

cp -- "$paths" original-paths
sed 's@/usr/local/bin@/build/private/bin@' original-paths > "$paths"
reject_haddock "machine-local path in documentation"
cp -- original-paths "$paths"
cp -- "$page" original-haddock
sed 's@/package/ollama-demo-0.1.0.0@/package/wrong-package@' original-haddock > "$page"
reject_haddock "missing Contents link"
cp -- original-haddock "$page"
printf '<p id="missing">Wrong source anchor</p>\n' > "$component/src/Main.html"
reject_haddock "missing heading for src/Main.html#main"
printf '<p id="main">Source for main</p>\n' > "$component/src/Main.html"
printf '<a href="file:///tmp/Prelude.html">Machine-local link</a>\n' >> "$page"
reject_haddock "machine-local path in documentation"
cp -- original-haddock "$page"
printf '<span>/ho</span><span>me/fixture/data</span>\n' >> "$page"
reject_haddock "machine-local path in documentation"
printf 'scratch: /var/tmp/fixture-prefix' > "$component/data.bin"
cp -- original-haddock "$page"
reject_haddock "data.bin: machine-local path in documentation"
printf 'URI: FILE:///opt/fixture/index' > "$component/data.bin"
reject_haddock "data.bin: machine-local path in documentation"
printf 'generic "file://" scheme and https://example.test/home/index' > "$component/data.bin"
"$checker" --check-haddock "$haddock"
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
