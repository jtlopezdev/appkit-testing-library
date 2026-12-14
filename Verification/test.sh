#!/bin/bash
# Verify completion outside the test process. A zero exit status by itself can
# hide the loss of a Swift Testing run when AppKit stops the main run loop.
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd -P)"
args=(-Xswiftc -warnings-as-errors)
serial=1
coverage=0
filter=""
package=""
usage() {
    printf 'Usage: test.sh --coverage or test.sh [--default-scheduling] [--filter PATTERN] [-c CONFIGURATION] [--package-path PATH]\n' >&2
    exit 2
}
# A coverage report is always for this package's entire test suite.
if [[ $# -eq 1 && "$1" == --coverage ]]; then
    coverage=1
    shift
fi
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
mkdir -p .build/test-runs
out="$(mktemp -d "$PWD/.build/test-runs/run.XXXXXXXX")"
if [[ $coverage -eq 1 ]]; then
    # Keep the logs and remove this run’s temporary instrumented build on exit.
    trap 'rm -rf -- "$out/build"' EXIT
    args+=(--enable-code-coverage --scratch-path "$out/build")
fi

run=("${args[@]}")
if [[ $serial -eq 1 ]]; then run+=(--no-parallel); fi
if [[ -n "$filter" ]]; then run+=(--filter "$filter"); fi
swift test "${run[@]}" --event-stream-output-path "$out/events.jsonl" 2>&1 | tee "$out/console.log"
swift test "${args[@]}" --skip-build list > "$out/discovery.txt"
xcrun swiftc -swift-version 6 -warnings-as-errors -parse-as-library \
    "$root/Tests/VerificationTests/Runner/RunCompletion.swift" "$root/Verification/CheckTests.swift" -o "$out/check"
"$out/check" "$out/discovery.txt" "$out/events.jsonl" "$out/console.log" "$filter"

if [[ $coverage -eq 1 ]]; then
    # On macOS SwiftPM can export just one test bundle's files in its JSON.
    # Read the merged profile and supply every test executable to LLVM.
    json="$(swift test "${args[@]}" --show-codecov-path)"
    profiles="$(dirname "$json")"
    bin="$(dirname "$profiles")"
    objects=()
    for bundle in "$bin"/*.xctest; do
        name="$(basename "$bundle" .xctest)"
        executable="$bundle/Contents/MacOS/$name"
        [[ -x "$executable" ]] || { echo "Missing test executable in $bundle" >&2; exit 1; }
        if [[ ${#objects[@]} -gt 0 ]]; then objects+=(-object); fi
        objects+=("$executable")
        echo "Coverage from $name"
    done
    xcrun llvm-cov report "${objects[@]}" -instr-profile="$profiles/default.profdata" \
        Sources/AppKitTesting/*.swift | tee "$out/coverage.txt"
fi
