#!/usr/bin/env bash
set -euo pipefail

# GFM rendering resolves wrapped and reference links and leaves example code
# escaped. Inspect the resulting HTML for links, including raw HTML anchors.
python3 - <<'PY'
from functools import cache
from html.parser import HTMLParser
from pathlib import Path
from subprocess import check_output
from sys import stderr
from urllib.parse import unquote, urlsplit


class Links(HTMLParser):
    def __init__(self, html):
        super().__init__()
        self.targets = []
        self.anchors = set()
        self.feed(html)

    def handle_starttag(self, tag, attributes):
        attributes = dict(attributes)
        if tag == 'a' and attributes.get('href') is not None:
            self.targets.append(attributes['href'])
        if 'id' in attributes:
            self.anchors.add(attributes['id'])
        if tag == 'a' and 'name' in attributes:
            self.anchors.add(attributes['name'])


@cache
def render(path):
    if path.suffix.lower() == '.md':
        html = check_output(['pandoc', '--from=gfm', '--to=html', str(path)], text=True)
    else:
        html = path.read_text(encoding='utf-8')
    return Links(html)


root = Path.cwd()
bad = False
for entry in Path('ci/sdist-files.txt').read_text(encoding='utf-8').splitlines():
    doc = root / entry
    if doc.suffix != '.md':
        continue
    for target in render(doc).targets:
        link = urlsplit(target)
        if link.scheme or link.netloc or target.startswith('//'):
            continue
        path = (doc.parent / unquote(link.path)).resolve() if link.path else doc
        if not path.is_relative_to(root) or not path.exists():
            print(f'{entry}: missing package link target {target}', file=stderr)
            bad = True
        elif link.fragment and (
            path.suffix.lower() not in {'.md', '.html', '.htm', '.svg'}
            or unquote(link.fragment) not in render(path).anchors
        ):
            print(f'{entry}: missing heading for {target}', file=stderr)
            bad = True
raise SystemExit(int(bad))
PY
