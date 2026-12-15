#!/bin/bash
# SPDX-FileCopyrightText: 2026 AppKitTesting contributors
# SPDX-License-Identifier: MPL-2.0
# Each condition starts in a fresh process. Do not run a timing benchmark
# in parallel with this study.
set -euo pipefail
cd "$(dirname "$0")/.."

if [[ $# -eq 0 ]]; then
    set -- field mounted abort tab tabField tabSerial
elif [[ $# -eq 1 && "$1" == --all ]]; then
    set -- idle field search mounted focus abort once twice sameTurn nextTurn serial \
        tab tabField tabSearch tabSerial tabSameTurn
fi
for condition in "$@"; do
    case "$condition" in
        idle|field|search|mounted|focus|abort|once|twice|sameTurn|nextTurn|serial) ;;
        tab|tabField|tabSearch|tabSerial|tabSameTurn) ;;
        *) echo "Unknown window condition $condition" >&2; exit 2 ;;
    esac
done

mkdir -p .build
out="$(mktemp -d "$PWD/.build/window-study.XXXXXXXX")"
echo "Temporary window study under $out"
study=Verification/WindowStudy
xcrun swiftc -swift-version 6 -parse-as-library -warnings-as-errors -O \
    "$study/Sources/WindowTrial.swift" -o "$out/PlainWindows"
args=(--package-path "$study" --scratch-path "$out/build" -c release)
swift build "${args[@]}" --product HostedWindows
bin="$(swift build "${args[@]}" --show-bin-path)"

run_window_trial() {
    local binary="$1" driver="$2" label="$3" expected="$4"
    local log="$out/$driver-$label.log"
    echo "$driver $label"
    "$binary" "$label" | tee "$log"
    # A successful exit with a partial or repeated batch must fail.
    local final="VERIFIED  $driver $label closed $expected windows in 4 batches."
    if ! awk -v windows="$expected" -v final="$final" '
        NR <= 4 {
            editors = windows - 96
            if (editors > NR) editors = NR
            if ($0 !~ /^Batch [1-4]  closed [0-9]+  live neighbors [0-9]+  editor windows [0-9]+  roots [0-9]+  target fields [0-9]+$/ ||
                $2 != NR || $4 != 24 * NR + editors || $7 > 24 * NR ||
                $10 > editors || $12 > $4 || $15 > editors) bad = 1
        }
        END { exit (NR != 5 || $0 != final || bad) }
    ' "$log"; then
        echo "Incomplete $driver $label trial. Inspect $log" >&2
        exit 1
    fi
}

for condition in "$@"; do
    case "$condition" in
        idle) count=96 ;;
        once) count=97 ;;
        twice) count=98 ;;
        *) count=100 ;;
    esac
    run_window_trial "$out/PlainWindows" AppKit "$condition" "$count"
    run_window_trial "$bin/HostedWindows" AppKitHost "$condition" "$count"
done
# Keep the binaries and logs on failure.
rm -rf -- "$out"
