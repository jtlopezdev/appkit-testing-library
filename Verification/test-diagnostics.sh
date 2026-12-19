#!/bin/bash
# SPDX-FileCopyrightText: 2026 AppKitTesting contributors
# SPDX-License-Identifier: MPL-2.0
# Exercise the failure path in a throwaway consumer. A compiler failure,
# an incomplete run or a successful expectation must not pass this probe.
set -euo pipefail
if [[ $# -gt 1 || ( $# -eq 1 && "$1" != --xcode ) ]]; then
    echo "Usage: Verification/test-diagnostics.sh [--xcode]" >&2
    exit 2
fi
cd "$(dirname "$0")/.."
mkdir -p .build
out="$(mktemp -d "$PWD/.build/diagnostics.XXXXXXXX")"
mkdir -p "$out/Tests/TagsTests" "$out/attachments"
cp Examples/Tags/Package.swift "$out/"
cp -R Examples/Tags/Sources "$out/"
cat > "$out/Tests/TagsTests/Probe.swift" <<'SWIFT'
import AppKit
import AppKitTesting
import AppKitTestingAssertions
import Testing

@Test @MainActor func probeFailure() throws {
    let field = NSSearchField()
    field.setAccessibilityLabel("sensitive-name")
    let label = NSTextField(labelWithString: "sensitive-label")
    let root = NSView()
    root.addSubview(field)
    root.addSubview(label)
    let host = try AppKitHost(root)
    defer { host.close() }
    field.frame = NSRect(x: 20, y: 60, width: 320, height: 28)
    label.frame = NSRect(x: 20, y: 10, width: 16, height: 28)
    let target = try host.searchField("sensitive-name")
    try target.focus()
    try host.typePrintableASCII("sensitive-value")
    host.expectUI("missing field to be focused", try host.searchField("sensitive-query").isFocused)
    host.expectUI("field to be unfocused", try !target.isFocused, on: target)
    let status = try host.staticText("sensitive-label")
    let layout = try status.textLayout
    label.sizeToFit()
    var calls = 0
    func checkLayout() -> Bool {
        calls += 1
        return layout.fitsWithoutClipping
    }
    host.expectUI("status to fit", checkLayout(), on: status, layout: layout)
    host.expectUI("new layout to fit", try status.textLayout.fitsWithoutClipping, on: status)
    try #require(calls == 1)
    label.removeFromSuperview()
    func loadStatus() throws -> Bool {
        throw NSError(domain: "sensitive-domain", code: 1, userInfo: [NSLocalizedDescriptionKey: "sensitive-error"])
    }
    host.expectUI("status callback to succeed", try loadStatus(), on: status)

    let document = NSTextView(frame: NSRect(x: 20, y: 110, width: 320, height: 100))
    document.setAccessibilityLabel("sensitive-document")
    root.addSubview(document)
    let expected = try host.textArea("sensitive-document")
    var reads = 0
    func focused(_ element: Element) throws -> Bool {
        reads += 1
        return try element.isFocused
    }
    try host.requireUI("search has focus", try focused(target), on: target)
    try #require(reads == 1)
    do {
        try host.requireUI("status is current", try status.isFocused, on: status, layout: layout)
        Issue.record("Continued after a stale target")
    } catch is ExpectationFailedError {}
    do {
        try host.requireUI("callback is available", try loadStatus())
        Issue.record("Continued after a thrown observation")
    } catch is ExpectationFailedError {}
    defer {
        #expect(reads == 2)
        print("PROBE completed")
    }
    try host.requireUI("document has focus", try focused(expected), on: expected)
    try host.typePrintableASCII("x")
    Issue.record("Continued after failed focus")
}
SWIFT
echo "Checking Swift Testing failure output in $out"
# On CI, identify the failing check without printing any consumer output.
stage="running the failing Swift Testing consumer"
trap 'printf "Diagnostic probe failed while %s (test-diagnostics.sh line %d).\n" "$stage" "$LINENO" >&2' ERR
code=0
if [[ $# -eq 1 ]]; then
    cd "$out"
    xcodebuild -list -json > schemes.json 2> list.log
    scheme=$(python3 -c 'import json; name, = json.load(open("schemes.json"))["workspace"]["schemes"]; print(name)')
    xcodebuild test -scheme "$scheme" -destination "platform=macOS,arch=$(uname -m)" \
        -derivedDataPath "$out/Derived" -parallel-testing-enabled NO \
        -resultBundlePath "$out/probe.xcresult" > "$out/log" 2>&1 || code=$?
    test "$code" = 65
    stage="checking the Xcode result and exporting attachments"
    xcrun xcresulttool get test-results summary --path probe.xcresult > summary.json
    xcrun xcresulttool get test-results tests --path probe.xcresult > tests.json
    xcrun xcresulttool export attachments --path probe.xcresult --output-path "$out/export" > export.log
    python3 -B - <<'PY'
import json, shutil, sys
from pathlib import Path

summary = json.loads(Path("summary.json").read_text())
if (summary["result"] != "Failed" or summary["failedTests"] != 1 or summary["totalTestCount"] != 1
        or summary["skippedTests"] or summary["expectedFailures"]):
    sys.exit("Expected the single probe to fail")
export = Path("export")
case, = json.loads((export / "manifest.json").read_text())
# Xcode can also attach a complete issue description. Check its privacy
# separately and count only the reports created by the helper.
for path in [Path("summary.json"), Path("tests.json"), *export.glob("*.txt")]:
    if "sensitive-" in path.read_text():
        sys.exit("The fixture marker leaked into the Xcode result")
for item in case["attachments"]:
    if item["suggestedHumanReadableName"].startswith("AppKit_"):
        shutil.copy(export / item["exportedFileName"], "attachments")
PY
else
    swift test --package-path "$out" --attachments-path "$out/attachments" > "$out/log" 2>&1 || code=$?
    test "$code" = 1
fi
# A nonzero exit is expected. Confirm the failed run actually finished and
# that every issue came from the caller, even if the log mentions other lines.
stage="checking completion and the seven caller locations"
test "$(grep -Fc 'PROBE completed' "$out/log")" = 1
test "$(grep -Ec 'Test run with 1 test .*failed after .* with 7 issues\.' "$out/log")" = 1
for line in 20 21 30 37 51 55 62; do
    test "$(grep -Ec "probeFailure\(\) recorded an issue at .*Probe\.swift:$line:" "$out/log")" = 1
done
grep -Fq 'Target: AXSearchField #' "$out/log"
stage="checking for seven separate failure attachments"
files=("$out"/attachments/*)
test "${#files[@]}" = 7
for heading in 'Expected missing field to be focused (missing)' 'Expected field to be unfocused (condition was false)' \
    'Expected status to fit (condition was false)' 'Expected status callback to succeed (observation threw)' \
    'Expected status is current (stale)' 'Expected callback is available (observation threw)' \
    'Expected document has focus (condition was false)'; do
    grep -Fq "$heading" "$out/log"
    grep -Fxq "$heading." "${files[@]}"
done
for path in "${files[@]}"; do
    test "$(grep -c '^Expected ' "$path")" = 1
done
stage="checking focus, action history and geometry"
for path in "$out/log" "${files[@]}"; do
    grep -Fq 'Actual focus: AXSearchField' "$path"
    grep -Fq 'focus, typePrintableASCII' "$path"
    grep -Fq 'visible=' "$path"
    if grep -Fq 'Expected field to be unfocused' "$path"; then
        grep -Fq 'Target: AXSearchField #' "$path"
    fi
    if grep -Fq 'Expected document has focus' "$path"; then
        grep -Fq 'Target: AXTextArea #' "$path"
    fi
    if grep -Fq 'Expected status is current' "$path"; then
        grep -Fq 'Target: stale' "$path"
        grep -Fq 'available=(16.0, 28.0)' "$path"
    fi
    if grep -Fq 'Expected status to fit' "$path"; then
        grep -Fq 'Target: AXStaticText #' "$path"
        grep -Fq 'available=(16.0, 28.0)' "$path"
        grep -Fq 'estimate=exceedsAvailableSpace' "$path"
        grep -Fq 'truncated=unknown' "$path"
    fi
    if grep -Fq 'Expected status callback to succeed' "$path"; then
        grep -Fq 'Target: stale' "$path"
    fi
    if grep -q 'sensitive-' "$path"; then
        echo "Diagnostic output exposed private fixture data." >&2
        exit 1
    fi
done
echo 'VERIFIED  Seven redacted issues and attachments at the caller, including throwing prerequisites.'
