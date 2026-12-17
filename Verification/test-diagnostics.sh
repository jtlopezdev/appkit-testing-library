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
    let target = try host.searchField("sensitive-name")
    try target.focus()
    try host.typePrintableASCII("sensitive-value")
    host.expectUI("missing field to be focused", try host.searchField("sensitive-query").isFocused)
    host.expectUI("field to be unfocused", try !target.isFocused, on: target)
    print("PROBE completed")
}
SWIFT
echo "Checking Swift Testing failure output in $out"
code=0
swift test --package-path "$out" --attachments-path "$out/attachments" > "$out/log" 2>&1 || code=$?
test "$code" = 1
grep -Fq 'PROBE completed' "$out/log"
grep -Fq 'Probe.swift:13:' "$out/log"
grep -Fq 'Probe.swift:14:' "$out/log"
grep -Fq 'Target: AXSearchField #' "$out/log"
files=("$out"/attachments/*)
test "${#files[@]}" = 2
for heading in 'Expected missing field to be focused (missing)' 'Expected field to be unfocused (condition was false)'; do
    grep -Fq "$heading" "$out/log"
    grep -Fq "$heading" "${files[@]}"
done
for path in "$out/log" "${files[@]}"; do
    grep -Fq 'Actual focus: AXSearchField' "$path"
    grep -Fq 'focus, typePrintableASCII' "$path"
    grep -Fq 'visible=' "$path"
    if grep -Fq 'Expected field to be unfocused' "$path"; then
        grep -Fq 'Target: AXSearchField #' "$path"
    fi
    if grep -q 'sensitive-' "$path"; then exit 1; fi
done
echo 'VERIFIED  Redacted issues and attachments for false and throwing conditions at the caller.'
