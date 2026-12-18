#!/bin/bash
# SPDX-FileCopyrightText: 2026 AppKitTesting contributors
# SPDX-License-Identifier: MPL-2.0
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build/documentation
work="$(mktemp -d "$PWD/.build/documentation/build.XXXXXXXX")"
trap 'rm -rf -- "$work"' EXIT

# Swift 6.2's package-wide dump also tries to load an unbuilt test runner.
# Build both products through their dependency and extract only those two modules.
build=(swift build --scratch-path "$work/package")
"${build[@]}" --target AppKitTestingAssertions
bin="$("${build[@]}" --show-bin-path)"
sdk="$(xcrun --sdk macosx --show-sdk-path)"
developer="$(xcrun --sdk macosx --show-sdk-platform-path)/Developer"
target="$(uname -m)-apple-macosx15.0"
for module in AppKitTesting AppKitTestingAssertions; do
    graphs="$work/$module"
    mkdir "$graphs"
    # SwiftPM uses Modules/ with its native engine and the product directory
    # with Swift Build. Preserve DocC links to the extension on AppKitHost.
    xcrun swift-symbolgraph-extract -module-name "$module" -target "$target" -sdk "$sdk" \
        -I "$bin/Modules" -I "$bin" -F "$developer/Library/Frameworks" -I "$developer/usr/lib" \
        -minimum-access-level public -skip-synthesized-members -emit-extension-block-symbols \
        -output-dir "$graphs"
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
