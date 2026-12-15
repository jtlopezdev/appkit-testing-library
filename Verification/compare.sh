#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ $# -eq 0 ]]; then
    revision="$(./Verification/comparison-revision.sh)"
    test_name=testVisibleObservations
elif [[ $# -eq 1 && "$1" == --probe ]]; then
    revision=""
    test_name=testDesktopInput
elif [[ $# -eq 1 && "$1" == --carets ]]; then
    revision=""
    test_name=testCaretPlacements
elif [[ $# -eq 1 && "$1" == --checkboxes ]]; then
    revision=""
    test_name=testCheckboxCenters
elif [[ $# -eq 1 && "$1" == --fitted ]]; then
    revision=""
    test_name=testFittedControls
else
    printf 'Usage: compare.sh [--probe|--carets|--checkboxes|--fitted]\n' >&2
    exit 2
fi

# A fresh directory prevents a skipped test from reusing a previous export.
mkdir -p .build/comparisons
out="$(mktemp -d "$PWD/.build/comparisons/run.XXXXXXXX")"
printf 'Collecting evidence under %s\n' "$out"

# A long comparison can span an update to Xcode or the selected toolchain.
# Sample before collecting either driver's observations and at each boundary.
check_toolchain() {
    local version build sdk sdk_build package driver compiler path_swift
    version="$(sw_vers -productVersion)"
    build="$(sw_vers -buildVersion)"
    arch="$(uname -m)"
    xcode="$(xcodebuild -version)"
    sdk="$(xcrun --sdk macosx --show-sdk-version)"
    sdk_build="$(xcrun --sdk macosx --show-sdk-build-version)"
    package="$(swift test --version)"
    # Swift can print its driver version to stderr without a newline.
    if ! {
        driver="$(xcrun swift --version)" &&
            compiler="$(xcrun swiftc --version)" &&
            path_swift="$(swift --version)"
    } 2>>"$out/toolchain.log"; then
        echo "Could not read the Swift versions. Inspect $out/toolchain.log" >&2
        exit 1
    fi
    os="macOS $version ($build)"
    swift="${driver%%$'\n'*}"
    if [[ -z "$version" || -z "$build" || -z "$arch" || -z "$xcode" || -z "$sdk" ||
        -z "$sdk_build" || -z "$package" || -z "$swift" ||
        "$path_swift" != "$driver" || "$compiler" != "$driver" ]]; then
        echo 'Cannot establish one Mac and Swift toolchain for this comparison.' >&2
        exit 1
    fi
    local current="$os | $arch | $xcode | $sdk ($sdk_build) | $package | $driver"
    if [[ -n "$initial" && "$initial" != "$current" ]]; then
        echo 'The OS, architecture, Xcode, SDK or Swift toolchain changed. Start a new comparison.' >&2
        exit 1
    fi
    initial="$current"
}
initial=""
check_toolchain

xcrun swiftc -O -swift-version 6 -warnings-as-errors -parse-as-library \
    Tests/VerificationTests/Shared/*.swift Tests/VerificationTests/Contract/*.swift \
    Verification/Compare.swift -o "$out/compare"
if [[ -n "$revision" ]]; then
    APPKIT_TESTING_APPEARANCE="" APPKIT_TESTING_EXPORT="$out/hidden.json" APPKIT_TESTING_ORDER_EXPORT="$out/center-order.json" \
        ./Verification/test.sh --filter VerificationTests
    test -s "$out/hidden.json"
    test -s "$out/center-order.json"
    ./Verification/comparison-revision.sh "$revision"
elif [[ "$test_name" == testCaretPlacements ]]; then
    APPKIT_TESTING_CARET_EXPORT="$out/placements.json" ./Verification/test.sh --filter HiddenCaretTests
    test -s "$out/placements.json"
elif [[ "$test_name" == testCheckboxCenters ]]; then
    APPKIT_TESTING_CHECKBOX_EXPORT="$out/checkboxes.json" ./Verification/test.sh --filter HiddenCheckboxTests
    test -s "$out/checkboxes.json"
elif [[ "$test_name" == testFittedControls ]]; then
    APPKIT_TESTING_FITTED_EXPORT="$out/fitted.json" ./Verification/test.sh --filter HiddenFittedTests
    test -s "$out/fitted.json"
fi
check_toolchain
printf 'Starting the visible reference app. XCUITest will use the keyboard and pointer.\n'
if ! xcodebuild -project Verification/Reference.xcodeproj -scheme Reference \
    -destination "platform=macOS,arch=$arch" -parallel-testing-enabled NO \
    -derivedDataPath "$PWD/.build/Reference" -resultBundlePath "$out/visible.xcresult" \
    "-only-testing:AppKitReferenceUITests/VisibleDriver/$test_name" test >"$out/xcodebuild.log" 2>&1; then
    grep -E "^SCOPE  |^AUDIT  |error: |TEST FAILED" "$out/xcodebuild.log" >&2 || true
    exit 1
fi
grep -E "^SCOPE  |^AUDIT  " "$out/xcodebuild.log" || true
printf 'The visible test finished. The desktop is free while the raw exports are checked.\n'
check_toolchain
if [[ -n "$revision" ]]; then ./Verification/comparison-revision.sh "$revision"; fi
xcrun xcresulttool get test-results summary --path "$out/visible.xcresult" > "$out/summary.json"
xcrun xcresulttool export attachments --path "$out/visible.xcresult" \
    --output-path "$out/attachments" --filter '*visible-observations*'

check_toolchain
if [[ -z "$revision" ]]; then
    exec "$out/compare" "$out" "$1" "$os" "$arch"
fi
./Verification/comparison-revision.sh "$revision"
corroborated=""
if [[ "$xcode" == $'Xcode 26.3\nBuild version 17C529' ]]; then
    corroborated="$(python3 -B Verification/runtime_warnings.py "$out")"
fi
"$out/compare" "$out" "$revision" clean \
    "$os" "$arch" \
    "$xcode" "$swift" "$corroborated"
check_toolchain
./Verification/comparison-revision.sh "$revision"
./Verification/visible-inputs.sh "$out/report.json" > "$out/report.sha256"
