#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build/replays
out="$(mktemp -d "$PWD/.build/replays/run.XXXXXXXX")"

check_inputs() {
    for report in Verification/Evidence/*.json; do
        if [[ ! -s "$report" ]]; then
            printf 'Replay requires a saved report under Verification/Evidence.\n' >&2
            exit 1
        fi
        ./Verification/visible-inputs.sh "$report" > "$out/current.sha256"
        if ! diff -u "${report%.json}.sha256" "$out/current.sha256"; then
            printf 'The reference sources or report changed. Record a new visible comparison before replaying.\n' >&2
            exit 1
        fi
    done
}

check_inputs
xcrun swiftc -swift-version 6 -warnings-as-errors -parse-as-library \
    Tests/VerificationTests/Shared/*.swift Tests/VerificationTests/Contract/*.swift \
    Verification/Replay.swift -o "$out/replay"
APPKIT_TESTING_EXPORT="$out/hidden.json" swift test -Xswiftc -warnings-as-errors --filter HiddenDriver
test -s "$out/hidden.json"
check_inputs
"$out/replay" "$out/hidden.json" Verification/Evidence/*.json
