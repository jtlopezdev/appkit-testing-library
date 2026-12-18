<!--
SPDX-FileCopyrightText: 2026 AppKitTesting contributors
SPDX-License-Identifier: MPL-2.0
-->

# Moon Rabbit migration with 0.4.0

The original tests detected **10 of 14** deliberate defects. The revised tests detected **14 of 14**. Both sets used Moon Rabbit at `d34e8ec` and AppKit Testing Library 0.4.0 on arm64 macOS 27.3 (26C62), Xcode 27.3 (27C47). The experiment changed the tests and their assertions. It did not compare different library versions.

## Detections by test

The selected methods varied by defect. Each row lists the same methods for both versions. A dash means none of the selected methods detected the change. Across **25 selected method–defect pairs**, detections rose from **11 to 23**. Every original detection remained. An unselected method contributes nothing to either count.

| Single change | Selected | Original detections | Revised detections |
| --- | --- | --- | --- |
| Drop the denial reply | A | A | A |
| Reply twice to a denied read | A | — | A |
| Offer consent for a stale request | A | A | A |
| Announce on the inactive tab too | B | B | B |
| Send the quit request to the other tab | B | B | B |
| Shorten the quit message | B | B | B |
| Constrain the quit notice to 10 points high | B | — | B |
| Change the empty picker message | C | C | C |
| Send the picker request to a distinct window | C | — | C |
| Leave stale picker rows after dismissal | D E G H I J K L | — | D E G H I J K L |
| Skip dismissal after reveal | E | E | E |
| Leave the controller open after hiding | D E L | D L | D E L |
| Clear the restored first responder | D J L | J | J |
| Poll hidden windows for directory changes | F | F | F |

| ID | Method in `TerminalWindowTests` |
| --- | --- |
| A | `clipboardReadUsesTheForegroundSnapshotFromPreparation()` |
| B | `quitTimeoutAnnouncesTheKeyWindowOnlyOnce()` |
| C | `filteredPickerAnnouncesOnlyTheClearAndKeepsANestedUpdate()` |
| D | `pickerRowsDistinguishMatchingTitlesWithoutOpeningOnFocus()` |
| E | `panePickerSelectsAnInactiveNativeTabAndItsExactPane()` |
| F | `directoryTickSkipsHiddenAndOccludedWindowsAndRevealRefreshesImmediately()` |
| G | `panePickerDoubleClickRestoresAMinimizedWindow()` |
| H | `panePickerKeepsTheSamePaneSelectedAsAttentionChangesItsRow()` |
| I | `panePickerRequiresANewSelectionWhenAFilteredPaneStopsNeedingInput()` |
| J | `panePickerEmptySearchAndEscapeRestoreSecureKeyboardEntry()` |
| K | `panePickerRejectsATargetWithADialogAndRechecksWhenItCloses()` |
| L | `keyboardCanLeaveFindAndPickerWhenTheChildTracksThePointer()` |

## What changed the outcome

- All eight stale-row failures included both native and accessible count assertions. Check [dismissal before cleanup](../../Migration.md#inspect-a-panel-after-native-dismissal).
- The wrong-window picker request passed the total check and failed the destination-filtered message check. A [window snapshot](../../README.md#short-queries-and-failure-reports) can now check both before dismissal.
- The quit notice had 10 points available for an estimated 32-point height. The failure measured [layout](../../README.md#check-whether-a-label-fits). It says nothing about the pixels drawn.
- The duplicate denial produced two replies. Collecting all callbacks exposed it independently of the library.

Only J supplied a known origin in the focus comparison. D and L passed with the defect in both versions. Keep the application test that verifies the next keystroke lands in the intended editor.

## Evidence and limits

This is a review of saved results. No desktop interaction was repeated. The restored source tree matched all 90 source files at the recorded revision. The review checked Xcode summaries, method identities, individual issues, completion logs and the mutation definitions. Each defect produced a relevant failed assertion in at least one version. A paired pass records a miss for that run. The saved data cannot independently prove every passing method traversed the changed branch.

All 12 methods passed in each of three original and four revised control runs, including restoration. Intersecting the executed source file and line pairs within each set gave the same 2,420 lines. One original run exercised 28 additional callback lines. All 2,448 lines from that run appeared in the full coverage archive.

The separate full Debug suite recorded 579 passes and four skips. Merged coverage was 5,494 of 5,566 lines (98.71% using Xcode’s counts). All 26 accessibility tests passed, but the quality check failed on a thread-priority warning in `testJumpToWaitingTerminalFromFind`. The warning also appeared on an isolated rerun and an earlier run. The separate Release suite passed nine tests. These figures do not enter the defect counts.

## Inconclusive attempts

The initial redirect could fall back to the intended panel. Both versions passed and the mutation was unproven. Another redirect failed to compile in both versions. Neither attempt counts as a miss. The scored replacement always created a distinct window. Keep raw bundles, logs and application sources outside the repository.
