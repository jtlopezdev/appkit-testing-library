#!/bin/bash
# SPDX-FileCopyrightText: 2026 AppKitTesting contributors
# SPDX-License-Identifier: MPL-2.0
# Exercise the failure path in a throwaway consumer. A compiler failure,
# an incomplete run or a successful expectation must not pass this probe.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build
out="$(mktemp -d "$PWD/.build/diagnostics.XXXXXXXX")"
mkdir -p "$out/Tests/TagsTests" "$out/attachments"
cp Examples/Tags/Package.swift "$out/"
cp -R Examples/Tags/Sources "$out/"
cp Examples/Tags/Tests/TagsTests/ExpectUI.swift "$out/Tests/TagsTests/"
cat > "$out/Tests/TagsTests/Probe.swift" <<'SWIFT'
import AppKit
import AppKitTesting
import Testing

@Test @MainActor func probeFailure() throws {
    let field = NSSearchField()
    field.setAccessibilityLabel("sensitive-name")
    let host = try AppKitHost(field)
    defer { host.close() }
    try host.searchField("sensitive-name").focus()
    try host.typePrintableASCII("sensitive-value")
    host.expectUI("missing field to be focused", try host.searchField("sensitive-query").isFocused)
    print("PROBE completed")
}
SWIFT
echo "Checking Swift Testing failure output in $out"
code=0
swift test --package-path "$out" --attachments-path "$out/attachments" > "$out/log" 2>&1 || code=$?
[[ "$code" == 1 ]]
grep -Fq 'PROBE completed' "$out/log"
grep -Fq 'Probe.swift:12' "$out/log"
files=("$out"/attachments/*)
[[ ${#files[@]} == 1 && -s "${files[0]}" ]]
for path in "$out/log" "${files[0]}"; do
    grep -Fq 'Expected missing field to be focused (missing)' "$path"
    grep -Fq 'Actual focus: AXSearchField' "$path"
    grep -Fq 'focus, typePrintableASCII' "$path"
    grep -Fq 'frame=' "$path"
    if grep -q 'sensitive-' "$path"; then exit 1; fi
done
echo 'VERIFIED  Redacted issue and attachment at the caller.'
