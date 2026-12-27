#!/bin/bash
# SPDX-FileCopyrightText: 2026 AppKitTesting contributors
# SPDX-License-Identifier: MPL-2.0
set -euo pipefail
source_root="$(cd "$(dirname "$0")/.." && pwd -P)"
library="$source_root"
modes=2
sampling=0
source=Verification/SelectionSweep.swift
if [[ $# -eq 2 && "$1" == --baseline ]]; then
    library="$(cd "$2" && pwd -P)"
    modes=1
elif [[ $# -eq 1 && "$1" == --sampling ]]; then
    sampling=1
    modes=4
elif [[ $# -eq 1 && "$1" == --viewport ]]; then
    source=Verification/SelectionViewport.swift
elif [[ $# -ne 0 ]]; then
    echo "Usage: $0 [--baseline PATH_TO_OLDER_CHECKOUT | --sampling | --viewport]" >&2
    exit 2
fi
cd "$source_root"
mkdir -p .build
out="$(mktemp -d "$PWD/.build/selection-sweep.XXXXXXXX")"
echo "Selection sweep under $out"
compile=(xcrun swiftc -swift-version 6 -warnings-as-errors -parse-as-library -target "$(uname -m)-apple-macosx15.0")
"${compile[@]}" -whole-module-optimization -package-name AppKitTestingLibrary -module-name AppKitTesting \
    -emit-module -emit-module-path "$out/AppKitTesting.swiftmodule" -emit-library -static \
    "$library"/Sources/AppKitTesting/*.swift -o "$out/libAppKitTesting.a"
if [[ $sampling -eq 1 ]]; then compile+=(-DSAMPLING); fi
if [[ $modes -eq 1 ]]; then compile+=(-DBASELINE); fi
"${compile[@]}" -I "$out" -L "$out" -lAppKitTesting "$source" -o "$out/sweep"
"$out/sweep" | tee "$out/results"
# AppKit can exit successfully before the test finishes.
if [[ "$source" == Verification/SelectionViewport.swift ]]; then
    diff -u - "$out/results" <<'END'
Viewport cold 16 trials 0 moves 0 additions
Viewport partial 16 trials 3 moves 2 additions
Viewport complete 16 trials 4 moves 3 additions
Completed viewport study.
END
    echo 'VERIFIED  All three viewport conditions.'
    exit 0
fi
awk -v modes="$modes" -v sampling="$sampling" '
    NR <= modes * 2 {
        engine = NR <= modes ? "TK1" : "TK2"
        indexInEngine = (NR - 1) % modes
        second = indexInEngine % 2
        if (NF != 10 || $1 != engine || $3 !~ /^[1-9][0-9]*$/ || $4 != "positions" ||
            (indexInEngine && $3 != previous)) bad = 1
        if (sampling) {
            split("clean pending backed dirty", names)
            if ($2 != names[indexInEngine+1] || $5 != $3 * 2 || $6 != "ranges" ||
                $7 != (engine == "TK2" && !second ? $3 : 0) || $8 != "affinities" ||
                $9 != $3 || $10 != "unchanged") bad = 1
        } else if ($2 != (second ? "reported" : "plain") || $5 != $3 * 3 || $6 != "returns" ||
            $7 != (second ? "rejected" : "accepted") || $8 != $3 ||
            $9 != "unchanged" || $10 != "accepted") bad = 1
        previous = $3
    }
    sampling && NR == modes * 2 + 1 {
        if ($0 != "Hosting 40 trials 8 ranges 4 carets 4 caret-affinities") bad = 1
    }
    END { exit (NR != modes * 2 + 1 + sampling || $0 != "Completed both selection sweeps." || bad) }
' "$out/results"
echo 'VERIFIED  All callback positions on both TextKit engines.'
