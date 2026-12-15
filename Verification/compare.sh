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
printf 'Starting the visible reference app. XCUITest will use the keyboard and pointer.\n'
arch="$(uname -m)"
if ! xcodebuild -project Verification/Reference.xcodeproj -scheme Reference \
    -destination "platform=macOS,arch=$arch" -parallel-testing-enabled NO \
    -derivedDataPath "$PWD/.build/Reference" -resultBundlePath "$out/visible.xcresult" \
    "-only-testing:AppKitReferenceUITests/VisibleDriver/$test_name" test >"$out/xcodebuild.log" 2>&1; then
    tail -n 60 "$out/xcodebuild.log" >&2
    exit 1
fi
printf 'The visible test finished. The desktop is free while the raw exports are checked.\n'
if [[ -n "$revision" ]]; then ./Verification/comparison-revision.sh "$revision"; fi
xcrun xcresulttool get test-results summary --path "$out/visible.xcresult" > "$out/summary.json"
xcrun xcresulttool export attachments --path "$out/visible.xcresult" \
    --output-path "$out/attachments" --filter '*visible-observations*'

os="macOS $(sw_vers -productVersion) ($(sw_vers -buildVersion))"
if [[ -z "$revision" ]]; then
    exec "$out/compare" "$out" "$1" "$os" "$arch"
fi
./Verification/comparison-revision.sh "$revision"
"$out/compare" "$out" "$revision" clean \
    "$os" "$arch" \
    "$(xcodebuild -version)" "$(xcrun swift --version | head -n 1)"
./Verification/comparison-revision.sh "$revision"
./Verification/visible-inputs.sh "$out/report.json" > "$out/report.sha256"
