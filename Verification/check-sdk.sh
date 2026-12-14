#!/bin/bash
# Check the build commands embedded in the actual Swift objects and test
# executables. The compiler and linker can choose different SDKs.
set -euo pipefail
sdk="$1"
bin="$2"
version="$(plutil -extract Version raw -o - "$sdk/SDKSettings.plist")"
platform="$(plutil -extract CanonicalName raw -o - "$sdk/SDKSettings.plist")"
if [[ -z "$version" || "$platform" != "macosx$version" ]]; then
    echo "Expected an installed macOS SDK." >&2
    exit 1
fi

tool="$(xcrun --find vtool)"
check_artifact() {
    local identity
    if [[ ! -f "$1" ]]; then
        echo "Missing SwiftPM artifact $1" >&2
        exit 1
    fi
    identity="$("$tool" -show-build "$1" | awk '$1 == "platform" { p=$2 } $1 == "sdk" { print p, $2 }')"
    if [[ "$identity" != "MACOS $version" ]]; then
        echo "Expected macOS SDK $version in $1, found '${identity:-no build version}'." >&2
        exit 1
    fi
}

objects=("$bin"/*.build/*.swift.o)
bundles=("$bin"/*.xctest)
for object in "${objects[@]}"; do check_artifact "$object"; done
for bundle in "${bundles[@]}"; do
    name="$(basename "$bundle" .xctest)"
    check_artifact "$bundle/Contents/MacOS/$name"
done
unit=executable
if [[ ${#bundles[@]} -ne 1 ]]; then unit=executables; fi
printf 'SDK  Verified macOS %s in %s Swift objects and %s test %s. Runtime macOS %s.\n' \
    "$version" "${#objects[@]}" "${#bundles[@]}" "$unit" "$(sw_vers -productVersion)"
