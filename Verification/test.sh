#!/bin/bash
# Verify completion outside the test process. A zero exit status by itself can
# hide the loss of a Swift Testing run when AppKit stops the main run loop.
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd -P)"
args=(-Xswiftc -warnings-as-errors)
serial=1
filter=""
package=""
usage() {
    printf 'Usage: test.sh [--default-scheduling] [--filter PATTERN] [-c CONFIGURATION] [--package-path PATH]\n' >&2
    exit 2
}
while [[ $# -gt 0 ]]; do
    if [[ "$1" == --default-scheduling ]]; then
        [[ $serial -eq 1 ]] || usage
        serial=0
        shift
        continue
    fi
    [[ $# -ge 2 && -n "${2:-}" ]] || usage
    case "$1" in
        -c|--configuration) args+=("$1" "$2") ;;
        --package-path)
            [[ -z "$package" ]] || usage
            package="$(cd -- "$2" && pwd -P)"
            ;;
        --filter)
            [[ -z "$filter" ]] || usage
            filter="$2"
            ;;
        *) usage ;;
    esac
    shift 2
done
cd "${package:-$root}"
run=("${args[@]}")
if [[ $serial -eq 1 ]]; then run+=(--no-parallel); fi
if [[ -n "$filter" ]]; then run+=(--filter "$filter"); fi

mkdir -p .build/test-runs
out="$(mktemp -d "$PWD/.build/test-runs/run.XXXXXXXX")"
swift test "${run[@]}" --event-stream-output-path "$out/events.jsonl" 2>&1 | tee "$out/console.log"
swift test "${args[@]}" --skip-build list > "$out/discovery.txt"
xcrun swiftc -swift-version 6 -warnings-as-errors -parse-as-library \
    "$root/Tests/VerificationTests/Runner/RunCompletion.swift" "$root/Verification/CheckTests.swift" -o "$out/check"
"$out/check" "$out/discovery.txt" "$out/events.jsonl" "$out/console.log" "$filter"
