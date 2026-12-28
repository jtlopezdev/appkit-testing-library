#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mode="${1:-}"
original=(Verification/Evidence/*.json)
current=(Verification/Evidence/f70d386/*.json)
reports=("${original[@]}" "${current[@]}")
review=0
case "$mode" in
    --report|--pair|--across-os|--compatibility|--matrix) review=1 ;;
esac
if [[ $# -eq 2 && "$mode" == --report && "$2" == *.json ]]; then
    reports=("$2")
elif [[ $# -eq 3 && "$mode" == --pair && "$2" == *.json && "$3" == *.json ]]; then
    reports=("$2" "$3")
elif [[ $# -eq 5 && ( "$mode" == --across-os || "$mode" == --compatibility ) &&
    "$2" == *.json && "$3" == *.json && "$4" == *.json && "$5" == *.json ]]; then
    reports=("$2" "$3" "$4" "$5")
elif [[ $# -gt 1 || ( $# -eq 1 && "$mode" != --appearances && "$mode" != --drawing && "$mode" != --matrix ) ]]; then
    echo "Usage: replay.sh [--appearances | --drawing | --matrix | --report REPORT.json | --pair EARLIER.json LATER.json | {--across-os|--compatibility} A1.json A2.json B1.json B2.json]" >&2
    exit 2
elif [[ ${#original[@]} -ne 6 || ${#current[@]} -ne 6 ]]; then
    echo "Expected six saved comparisons from each of the two recorded revisions." >&2
    exit 1
fi
mkdir -p .build/replays
out="$(mktemp -d "$PWD/.build/replays/run.XXXXXXXX")"

check_inputs() {
    for report in "${reports[@]}"; do
        if [[ ! -s "$report" ]]; then
            printf 'Missing or empty comparison report %s.\n' "$report" >&2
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
        elif [[ $review -eq 1 ]]; then
            printf 'Manual review requires the tested Git commit %s locally.\n' "$revision" >&2
            exit 1
        else
            printf 'Commit %s unavailable locally. Checked the saved manifest only.\n' "$revision"
        fi
    done
}

check_inputs
xcrun swiftc -swift-version 6 -warnings-as-errors -parse-as-library \
    Tests/VerificationTests/Shared/*.swift Tests/VerificationTests/Contract/*.swift \
    Verification/Replay.swift -o "$out/replay"

# A duplicate should fail after two successful individual replays. Exercise
# the merged output a CI log sees, including the last line and exit status.
check_duplicate() {
    local report="${reports[0]}" log="$out/duplicate.log" code=0
    "$out/replay" --pair "$out/hidden.json" "$out/hidden-alternate.json" "$report" "$report" > "$log" 2>&1 || code=$?
    if [[ "$code" != 1 || "$(tail -n 1 "$log")" != "Offline comparison failed. Supply two different reports in chronological order." ]]; then
        echo "Duplicate comparison must fail with an intact final diagnostic. Inspect $log" >&2
        exit 1
    fi
}

replay() {
    local appearance="$1" result="$2"
    shift 2
    local drawing=""
    if [[ "$mode" == --drawing ]]; then drawing="$out/$result-drawing.json"; fi
    APPKIT_TESTING_ALTERNATE_EXPORT="$out/$result-alternate.json" \
    APPKIT_TESTING_DRAWING="$drawing" APPKIT_TESTING_APPEARANCE="$appearance" APPKIT_TESTING_EXPORT="$out/$result.json" \
        ./Verification/test.sh --filter HiddenDriver "$@" | tee "$out/$result.log"
    test -s "$out/$result.json"
    test -s "$out/$result-alternate.json"
    if [[ -n "$appearance" ]]; then
        grep -F "MEASURE  $appearance verified and released " "$out/$result.log" >/dev/null || {
            echo "Missing appearance and teardown checks for $appearance" >&2
            exit 1
        }
    fi
    check_inputs
    if [[ "$mode" == --drawing ]]; then
        test -s "$drawing"
        "$out/replay" --drawing "$appearance" "$drawing" "$out/$result.json" "$out/$result-alternate.json" "${reports[@]}"
    elif [[ "$mode" == --appearances || "$mode" == --report ]]; then
        "$out/replay" "$out/$result.json" "$out/$result-alternate.json" "${reports[@]}"
    else
        # Ordinary replay checks the matrix with the same fresh export. Only
        # explicit review requires Git history in addition to the manifests.
        local comparison="$mode"
        if [[ -z "$comparison" ]]; then comparison=--matrix; fi
        "$out/replay" "$comparison" "$out/$result.json" "$out/$result-alternate.json" "${reports[@]}"
    fi
}

if [[ $# -eq 0 || $review -eq 1 ]]; then
    replay "" hidden
    if [[ -z "$mode" ]]; then check_duplicate; fi
else
    for appearance in aqua darkAqua vibrantLight vibrantDark; do
        replay "$appearance" "$appearance" -c release
    done
fi
