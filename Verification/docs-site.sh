#!/bin/bash
# SPDX-FileCopyrightText: 2026 AppKitTesting contributors
# SPDX-License-Identifier: MPL-2.0
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build/docs-site
work="$(mktemp -d "$PWD/.build/docs-site.XXXXXXXX")"
trap 'rm -rf -- "$work"' EXIT
site="$work/appkit-testing-library"
mkdir "$site"
cat > "$site/index.html" <<'HTML'
<!doctype html>
<html lang="en">
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>AppKit Testing Library · API reference</title>
<style>
:root { color-scheme: light dark; font: 110%/1.6 system-ui }
body { max-width: 42rem; margin: 8vh auto; padding: 0 1rem }
h1 { line-height: 1.2 } a { text-underline-offset: .2em }
li { margin-block: 1rem }
</style>
<h1>AppKit Testing Library</h1>
<p>Choose a version and product. Use the DocC navigator to filter symbols by name.</p>
<ul>
HTML

build_version() {
    local version="$1" root="$2" module archive path out name
    (cd "$root" && ./Verification/docs.sh)
    printf '<li><strong>%s</strong>' "$version" >> "$site/index.html"
    for module in AppKitTesting AppKitTestingAssertions; do
        archive="$root/.build/documentation/$module.doccarchive"
        path="$version/$module"
        out="$site/$path"
        name="$(echo "$module" | tr '[:upper:]' '[:lower:]')"
        mkdir -p "$site/$version"
        xcrun docc process-archive transform-for-static-hosting "$archive" \
            --output-path "$out" --hosting-base-path "/appkit-testing-library/$path"
        python3 - "$out" <<'PYTHON'
import json
from pathlib import Path
import sys

root = Path(sys.argv[1])
nodes = json.loads((root / "index/index.json").read_text())["interfaceLanguages"]["swift"]
if not nodes:
    sys.exit("Empty DocC navigator")
while nodes:
    node = nodes.pop()
    nodes.extend(node.get("children", []))
    if "path" in node and not (root / node["path"].lstrip("/") / "index.html").is_file():
        sys.exit("Missing static page for " + node["path"])
PYTHON
        grep -Fq "/appkit-testing-library/$path/" "$out/documentation/$name/index.html"
        printf ' · <a href="%s/documentation/%s/">%s</a>' "$path" "$name" "$module" >> "$site/index.html"
    done
    echo '</li>' >> "$site/index.html"
}

# Only publish tagged sources. Local previews also exercise the working tree.
if [[ $# == 0 ]]; then
    build_version development "$PWD"
    grep -Fq 'textArea(' "$site/development/AppKitTesting/index/index.json"
    grep -Fq 'requireUI(' "$site/development/AppKitTestingAssertions/index/index.json"
    grep -Fq 'fitsWithoutClipping' "$site/development/AppKitTesting/index/index.json"
    grep -Fq 'snapshot(for:' "$site/development/AppKitTesting/index/index.json"
elif [[ $# != 1 || "$1" != --releases ]]; then
    exit 2
fi
git tag --sort=-version:refname --merged HEAD > "$work/tags"
grep -Fxq 0.4.0 "$work/tags"
latest=""
while read -r tag; do
    [[ "$tag" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || continue
    if [[ -z "$latest" ]]; then latest="$tag"; fi
    root="$work/$tag"
    mkdir -p "$root/Verification"
    git archive "refs/tags/$tag" Package.swift Sources Tests | tar -xf - -C "$root"
    cp Verification/docs.sh "$root/Verification/"
    build_version "$tag" "$root"
    if [[ "$tag" == 0.4.0 ]]; then break; fi
done < "$work/tags"
echo '</ul></html>' >> "$site/index.html"
# Replace the preview only after all archives and their base paths check out.
if [[ -e .build/docs-site/appkit-testing-library ]]; then
    mv .build/docs-site/appkit-testing-library "$work/previous"
fi
mv "$site" .build/docs-site/appkit-testing-library
printf '%s\n' "$latest" > .build/docs-site/latest
echo 'VERIFIED  Versioned DocC site in .build/docs-site/appkit-testing-library'
