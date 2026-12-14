#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

# A fresh directory prevents a skipped test from reusing a previous export.
mkdir -p .build/comparisons
out="$(mktemp -d "$PWD/.build/comparisons/run.XXXXXXXX")"
printf 'Collecting evidence under %s\n' "$out"
revision="$(git rev-parse HEAD 2>/dev/null || echo unversioned)"
state=clean
if [[ "$revision" = unversioned || -n "$(git status --porcelain)" ]]; then state=modified; fi

xcrun swiftc -swift-version 6 -warnings-as-errors -parse-as-library \
    Tests/VerificationTests/Shared/*.swift Tests/VerificationTests/Contract/*.swift \
    Verification/Compare.swift -o "$out/compare"
APPKIT_TESTING_EXPORT="$out/hidden.json" swift test -Xswiftc -warnings-as-errors \
    --filter VerificationTests
test -s "$out/hidden.json"

printf 'Starting the visible reference app. XCUITest will use the keyboard and pointer.\n'
if ! xcodebuild -project Verification/Reference.xcodeproj -scheme Reference \
    -destination "platform=macOS,arch=$(uname -m)" -parallel-testing-enabled NO \
    -derivedDataPath "$PWD/.build/Reference" -resultBundlePath "$out/visible.xcresult" \
    test >"$out/xcodebuild.log" 2>&1; then
    tail -n 60 "$out/xcodebuild.log" >&2
    exit 1
fi
xcrun xcresulttool get test-results summary --path "$out/visible.xcresult" > "$out/summary.json"
xcrun xcresulttool export attachments --path "$out/visible.xcresult" \
    --output-path "$out/attachments" --filter '*visible-observations*'

if [[ "$revision" != unversioned ]]; then
    if [[ "$revision" != "$(git rev-parse HEAD)" || -n "$(git status --porcelain)" ]]; then state=modified; fi
fi
"$out/compare" "$out" "$revision" "$state" \
    "macOS $(sw_vers -productVersion) ($(sw_vers -buildVersion))" "$(uname -m)" \
    "$(xcodebuild -version)" "$(xcrun swift --version | head -n 1)"
./Verification/visible-inputs.sh "$out/report.json" > "$out/report.sha256"
