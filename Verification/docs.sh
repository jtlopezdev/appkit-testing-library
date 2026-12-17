#!/bin/bash
# SPDX-FileCopyrightText: 2026 AppKitTesting contributors
# SPDX-License-Identifier: MPL-2.0
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build/documentation
work="$(mktemp -d "$PWD/.build/documentation/build.XXXXXXXX")"
trap 'rm -rf -- "$work"' EXIT

# SwiftPM's output directory differs between build systems. Use only graphs
# from this build, including the optional product's extension on AppKitHost.
swift package --scratch-path "$work/package" dump-symbol-graph --skip-synthesized-members
for module in AppKitTesting AppKitTestingAssertions; do
    graphs="$work/$module"
    mkdir "$graphs"
    find "$work/package" -name "$module.symbols.json" -exec cp {} "$graphs/" \;
    find "$work/package" -name "$module@*.symbols.json" -exec cp {} "$graphs/" \;
    test -s "$graphs/$module.symbols.json"
    archive=".build/documentation/$module.doccarchive"
    xcrun docc convert "Sources/$module/$module.docc" --additional-symbol-graph-dir "$graphs" \
        --output-path "$archive" --warnings-as-errors --emit-lmdb-index
    test -s "$archive/index/index.json"
    test -s "$archive/index/navigator.index"
    test -s "$archive/index/data.mdb"
    echo "Generated $archive"
done
grep -Fq 'requestContentSize' .build/documentation/AppKitTesting.doccarchive/index/index.json
grep -Fq 'expectUI' .build/documentation/AppKitTestingAssertions.doccarchive/index/index.json
echo 'VERIFIED  Both DocC archives contain indexed public APIs.'
