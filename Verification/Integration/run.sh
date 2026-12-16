#!/bin/bash
# SPDX-FileCopyrightText: 2026 AppKitTesting contributors
# SPDX-License-Identifier: MPL-2.0
set -euo pipefail
if [[ $# -ne 1 || "$1" != --visible ]]; then
    echo "Usage: Verification/Integration/run.sh --visible (exclusive, unlocked test Mac only)" >&2
    exit 2
fi
cd "$(dirname "$0")/../.."
arch="$(uname -m)"
[[ "$arch" == arm64 ]] || { echo "Notebook journeys require arm64." >&2; exit 1; }
mkdir -p .build/integration
out="$(mktemp -d "$PWD/.build/integration/run.XXXXXXXX")"
echo "INTEGRATION HOST $(sw_vers -productVersion) ($(sw_vers -buildVersion)), $arch"
xcodebuild -version
# The UI test process is a read-only observer of the app's data. The shell
# prepares separate cards and retains exclusive responsibility for cleanup.
umask 077
fixtures=()
cleanup() {
    for directory in "${fixtures[@]}"; do
        unlink "$directory/card.json" || true
        rmdir "$directory" || true
    done
}
trap cleanup EXIT
for scenario in keyboard menu wrongFocus staleWrite stalePaint; do
    token="$(uuidgen)"
    directory="/private/tmp/Notebook-$token"
    mkdir -m 700 "$directory"
    fixtures+=("$directory")
    printf '%s' '{"title":"atlas","owner":"kim","revision":0}' > "$directory/card.json"
    export "TEST_RUNNER_NOTEBOOK_${scenario}=$token"
done
xcodebuild -project Verification/Integration/Notebook.xcodeproj -scheme Notebook \
    -destination "platform=macOS,arch=arm64" -parallel-testing-enabled NO \
    -derivedDataPath "$out/Build" -resultBundlePath "$out/Journey.xcresult" \
    -only-testing:NotebookUITests/NotebookJourney test > "$out/xcodebuild.log" 2>&1 || {
        grep -E '^INTEGRATION |error:|^Test Case |TEST FAILED' "$out/xcodebuild.log" || true
        exit 1
    }
grep '^INTEGRATION ' "$out/xcodebuild.log"
xcrun xcresulttool get test-results summary --path "$out/Journey.xcresult" > "$out/summary.json"
python3 - "$out" <<'PY'
from collections import Counter
import json, pathlib, sys
out = pathlib.Path(sys.argv[1])
summary = json.loads((out / 'summary.json').read_bytes())
lines = (out / 'xcodebuild.log').read_text().splitlines()
completed = Counter(line.split()[2] for line in lines if line.startswith('INTEGRATION PASS '))
cases = ['keyboard', 'menu', 'wrongFocus', 'staleWrite', 'stalePaint']
for case in cases:
    expected = ['launch'] + (['tags'] if case == 'menu' else []) + ['sheet']
    if case == 'wrongFocus':
        expected += ['misdirected', 'escape']
    else:
        expected += ['focus', 'validation', 'tab', 'shift-tab', 'save', 'escape', 'relaunch']
    checks = [line.split()[3] for line in lines if line.startswith('INTEGRATION CHECK ' + case + ' ')]
    if checks != expected:
        sys.exit(f'Incomplete journey for {case}: {checks}')
if completed != Counter(cases) or summary['result'] != 'Passed' or not (
    summary['passedTests'] == summary['totalTestCount'] == len(cases)
    and summary['skippedTests'] == summary['expectedFailures'] == 0
):
    sys.exit('Incomplete integration run')
warnings = summary.get('runtimeWarnings')
print('INTEGRATION WARNING-COUNT', len(warnings) if isinstance(warnings, list) else 'unknown')
print('INTEGRATION VERIFIED 5/5, 9 launches including 4 reopens, 3 deliberate faults')
PY
