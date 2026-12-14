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
        revision="$(plutil -extract revision raw -o - "$report")"
        if [[ ! "$revision" =~ ^[0-9a-f]{40}$ ]]; then
            printf 'Expected an exact Git revision in %s.\n' "$report" >&2
            exit 1
        fi
        if git cat-file -e "$revision^{commit}" 2>/dev/null; then
            ./Verification/visible-inputs.sh "$report" "$revision" > "$out/recorded.sha256"
            if ! diff -u "$out/recorded.sha256" "$out/current.sha256"; then
                printf 'Visible sources differ from the recorded Git revision %s.\n' "$revision" >&2
                exit 1
            fi
        else
            printf 'Commit %s unavailable locally. Checked the saved manifest only.\n' "$revision"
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
