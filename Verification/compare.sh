#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
revision="$(./Verification/comparison-revision.sh)"

# A fresh directory prevents a skipped test from reusing a previous export.
mkdir -p .build/comparisons
out="$(mktemp -d "$PWD/.build/comparisons/run.XXXXXXXX")"
printf 'Collecting evidence under %s\n' "$out"

xcrun swiftc -O -swift-version 6 -warnings-as-errors -parse-as-library \
    Tests/VerificationTests/Shared/*.swift Tests/VerificationTests/Contract/*.swift \
    Verification/Compare.swift -o "$out/compare"
APPKIT_TESTING_APPEARANCE="" APPKIT_TESTING_EXPORT="$out/hidden.json" APPKIT_TESTING_ORDER_EXPORT="$out/center-order.json" \
    ./Verification/test.sh --filter VerificationTests
test -s "$out/hidden.json"
test -s "$out/center-order.json"

./Verification/comparison-revision.sh "$revision"
printf 'Starting the visible reference app. XCUITest will use the keyboard and pointer.\n'
if ! xcodebuild -project Verification/Reference.xcodeproj -scheme Reference \
    -destination "platform=macOS,arch=$(uname -m)" -parallel-testing-enabled NO \
    -derivedDataPath "$PWD/.build/Reference" -resultBundlePath "$out/visible.xcresult" \
    test >"$out/xcodebuild.log" 2>&1; then
    tail -n 60 "$out/xcodebuild.log" >&2
    exit 1
fi
printf 'The visible test finished. The desktop is free while the raw exports are checked.\n'
./Verification/comparison-revision.sh "$revision"
xcrun xcresulttool get test-results summary --path "$out/visible.xcresult" > "$out/summary.json"
xcrun xcresulttool export attachments --path "$out/visible.xcresult" \
    --output-path "$out/attachments" --filter '*visible-observations*'

./Verification/comparison-revision.sh "$revision"
"$out/compare" "$out" "$revision" clean \
    "macOS $(sw_vers -productVersion) ($(sw_vers -buildVersion))" "$(uname -m)" \
    "$(xcodebuild -version)" "$(xcrun swift --version | head -n 1)"
./Verification/comparison-revision.sh "$revision"
./Verification/visible-inputs.sh "$out/report.json" > "$out/report.sha256"
