#!/bin/bash
# SPDX-FileCopyrightText: 2026 AppKitTesting contributors
# SPDX-License-Identifier: MPL-2.0
set -euo pipefail
cd "$(dirname "$0")/../.."
if [[ $# -gt 1 || ( $# -eq 1 && "$1" != --visible ) ]]; then
    echo "Usage: Verification/Migration/check.sh [--visible]" >&2
    exit 2
fi
mkdir -p .build
work="$(mktemp -d "$PWD/.build/migration.XXXXXXXX")"
echo "Checking migration fixtures under $work"
inputs() {
    sw_vers
    xcodebuild -version
    xcrun swiftc --version
    shasum -a 256 Package.swift Sources/AppKitTesting/*.swift Tests/VerificationTests/Migration*.swift \
        Verification/Migration/{Migration*.swift,check.sh,validate.py}
}
inputs > "$work/initial"
./Verification/test.sh --filter MigrationEvidenceTests 2>&1 | tee "$work/hidden.log"
(cd Verification/Migration && python3 -B -c 'import sys, validate; validate.hidden_cases(sys.stdin.read())') \
    < "$work/hidden.log"

# Copy only the project settings. This app, its identifier, controls and UI
# tests are independent of the recorded reference application's sources.
project=Verification/Reference.xcodeproj
mkdir -p "$work/$project/xcshareddata/xcschemes" "$work/Verification/"{App,UITests} \
    "$work/Tests/VerificationTests/"{Shared,Form}
cp "$project/FixtureInfo.plist" "$work/$project/"
cp "$project/xcshareddata/xcschemes/Reference.xcscheme" "$work/$project/xcshareddata/xcschemes/"
sed 's/local.appkittesting.reference/local.appkittesting.migration/g' \
    "$project/project.pbxproj" > "$work/$project/project.pbxproj"
cp Tests/VerificationTests/MigrationFixtures.swift Verification/Migration/MigrationApp.swift "$work/Verification/App/"
cp Verification/Migration/MigrationTests.swift "$work/Verification/UITests/"
build=(xcodebuild -project "$work/$project" -scheme Reference -destination "platform=macOS,arch=$(uname -m)"
    -parallel-testing-enabled NO -derivedDataPath "$work/data")
if ! "${build[@]}" build-for-testing > "$work/build.log" 2>&1; then
    grep -E 'error:|warning:' "$work/build.log" >&2
    exit 1
fi
echo 'Built both targets without launching the app.'
inputs | diff -u "$work/initial" -
if [[ $# == 0 ]]; then exit 0; fi

echo 'Visible probe and migration comparison starting. XCUITest will use the desktop.'
if ! make desktop-probe > "$work/probe.log" 2>&1; then
    echo "Desktop probe failed. See $work/probe.log. The comparison did not start." >&2
    exit 1
fi
grep '^DESKTOP  ' "$work/probe.log"
if ! "${build[@]}" test-without-building -resultBundlePath "$work/visible.xcresult" \
    -only-testing:AppKitReferenceUITests/MigrationTests/testMigration > "$work/visible.log" 2>&1; then
    grep -E 'error:|failed|failure' "$work/visible.log" | tail -10 >&2
    exit 1
fi
echo 'The desktop is free.'
xcrun xcresulttool get test-results summary --path "$work/visible.xcresult" > "$work/summary.json"
xcrun xcresulttool export attachments --path "$work/visible.xcresult" --output-path "$work/attachments" \
    --filter '*migration-observations*'
inputs | diff -u "$work/initial" -
python3 -B Verification/Migration/validate.py "$work"
