#!/bin/bash
# Verify completion outside the test process. A zero exit status by itself can
# hide the loss of a Swift Testing run when AppKit stops the main run loop.
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd -P)"
args=(-Xswiftc -warnings-as-errors)
serial=1
coverage=0
sanitizer=""
sdk=""
filter=""
package=""
usage() {
    printf 'Usage: test.sh --coverage or test.sh [--sdk PATH] [--sanitize address|thread] [--default-scheduling] [--filter PATTERN] [-c CONFIGURATION] [--package-path PATH]\n' >&2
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
        --sdk)
            [[ -z "$sdk" && -f "$2/SDKSettings.plist" ]] || usage
            sdk="$(cd -- "$2" && pwd -P)"
            # With Swift 6.4.2 the default engine ignored --sdk, and the
            # native linker also needed SDKROOT. Check both results below.
            export SDKROOT="$sdk"
            args+=(--build-system native --sdk "$sdk")
            ;;
        --sanitize)
            [[ -z "$sanitizer" && ( "$2" == address || "$2" == thread ) ]] || usage
            sanitizer="$2"
            args+=(--sanitize "$sanitizer")
            ;;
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
if [[ $coverage -eq 1 || -n "$sanitizer" || -n "$sdk" ]]; then
    # Keep the logs and remove this run's temporary build on exit.
    trap 'rm -rf -- "$out/build"' EXIT
    args+=(--scratch-path "$out/build")
    if [[ $coverage -eq 1 ]]; then args+=(--enable-code-coverage); fi
fi

run=("${args[@]}")
if [[ -n "$sdk" ]]; then
    swift build "${args[@]}" --build-tests 2>&1 | tee "$out/build.log"
    bin="$(swift build "${args[@]}" --show-bin-path)"
    /bin/bash "$root/Verification/check-sdk.sh" "$sdk" "$bin" | tee "$out/sdk.log"
    run+=(--skip-build)
fi
if [[ $serial -eq 1 ]]; then run+=(--no-parallel); fi
if [[ -n "$filter" ]]; then run+=(--filter "$filter"); fi
/bin/bash "$root/Verification/capture-test.sh" "$out" \
    swift test "${run[@]}" --event-stream-output-path "$out/events.jsonl"
swift test "${args[@]}" --skip-build list > "$out/discovery.txt"
if [[ -n "$sanitizer" ]]; then
    bin="$(swift build "${args[@]}" --show-bin-path)"
    if [[ "$sanitizer" == address ]]; then runtime=asan; else runtime=tsan; fi
    for bundle in "$bin"/*.xctest; do
        name="$(basename "$bundle" .xctest)"
        executable="$bundle/Contents/MacOS/$name"
        if ! xcrun otool -L "$executable" | grep -F "libclang_rt.${runtime}_osx_dynamic.dylib" >/dev/null; then
            echo "Could not verify $sanitizer sanitizer instrumentation in $name." >&2
            exit 1
        fi
        echo "Verified $sanitizer sanitizer runtime in $name"
    done
fi
xcrun swiftc -swift-version 6 -warnings-as-errors -parse-as-library \
    "$root/Tests/VerificationTests/Runner/RunCompletion.swift" "$root/Verification/CheckTests.swift" -o "$out/check"
check=("$out/check" "$out/discovery.txt" "$out/events.jsonl" "$out/console.log" "$filter")
if grep -q '[^)]$' "$out/discovery.txt"; then
    # SwiftPM's native engine emits one XCTest bundle per package. The
    # Swift Build engine emits one per target without this description.
    bin="$(swift build "${args[@]}" --show-bin-path)"
    if [[ -f "$bin/description.json" ]]; then check+=("$bin/description.json"); fi
fi
"${check[@]}"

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
