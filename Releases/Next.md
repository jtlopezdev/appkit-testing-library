<!--
SPDX-FileCopyrightText: 2026 AppKitTesting contributors
SPDX-License-Identifier: MPL-2.0
-->

# Development build · 5d43b75

**In the Moon Rabbit study at `8ef839a`, the component tests missed two of seven defects that XCUITest caught.** Both required the running app. Keep ⌘F and a check that the first line typed after Escape reaches the original terminal. All five shared checks failed on their intended defect. See the [observations](../Verification/MoonRabbit/8ef839a.json), [drivers and instrumentation](../Verification/MoonRabbit/README.md) and [migration cookbook](../Migration.md).

| Defect | Hidden | Visible | What the check establishes |
| --- | --- | --- | --- |
| Missing Find name | Caught | Caught | The exact accessible name survives |
| Duplicate feedback | Caught | Caught | One “No matches” request in each control run. The visible app recorded a marker just before posting |
| Lost selection | Caught | Caught | The next edit replaces the query |
| Truncated picker status | Caught | Caught | Three hidden widths and an independent visible width check. The visible screenshot confirmed an ellipsis |
| Stale badge | Caught | Caught | The image name changes after an update |
| Missing ⌘F shortcut | Passed (outside scope) | Caught | Only the running app routes the menu command |
| Wrong terminal after Escape | Passed (outside scope) | Caught | Only the running app restores focus across panes |

These deliberately chosen examples cannot predict a general miss rate. The standard reference workflows and Moon Rabbit use different fixtures and denominators. Do not combine them.

## Changes for consumers

- `button`, `searchField` and `staticText` return one captured element. Use the existing locator for a fresh read after a replacement.
- `textLayout` measures intrinsic size, required size, fit and ancestor clipping. Check neighboring rectangles with `overlaps`. Label truncation is uncertain on overflow. `hasTruncatedGlyphs` inspects a TextKit 1 view without switching a TextKit 2 view to compatibility mode.
- `failureReport()` captures focus, state, frames, clipping and recent interaction attempts while omitting fixture strings. Use `failureReport(for: field)` to identify the target by row number. The optional [Swift Testing helper](../Examples/Tags/Tests/TagsTests/ExpectUI.swift) attaches this report for a false or throwing check.
- `AnnouncementRecorder` accepts a window callback and preserves duplicate requests. It cannot intercept system posts or verify speech.

## Text fit

In [1,752 offscreen checks](../Verification/README.md#compare-label-fit-with-appkit-drawing), all 658 labels reported as fully visible matched their reference drawing. The estimate was conservative in 51 cases. In 309 single-line cases, the frame met or exceeded the intrinsic width while the drawing differed. Keep the fit assertion and a visible test for exact appearance.

## Verification

Measured on Apple Silicon, macOS 27.3 (26C62), Xcode 27.3 (27C47) and Swift 6.4.4. The last library source changes after `8ef839a` reject a stale TextKit 1 reading after an accessibility callback and include refused button shortcuts in the diagnostic history. They do not change the visible driver.

- **Fresh comparisons** [One complete pair at `8ef839a`](../Verification/Evidence/8ef839a/a.json) matched 5,165 ordered observations in 17 workflows per driver. The validator rejected 77,838 altered exports and 13,121 altered supporting checks. The Moon Rabbit study ran separately with one hidden priority inversion and zero XCUITest runtime warnings. A repeat and a later desktop probe timed out during local authentication before running a visible test. There is no fresh pair at `5d43b75`.
- **Replay** New hidden runs at `5d43b75` matched that recording, the 12 recordings from `32336a8` and `f70d386`, and all [eight hidden Moon Rabbit rows](../Verification/MoonRabbit/5d43b75.json). All six compatibility checks passed. Strict cross-version review still failed on missing macOS 15 warning counts and differences between the tools used on macOS 26 and 27.
- **Defects** Reference workflows at `8ef839a` only, both 121, visible only 0, hidden only 0, neither 0. Supplementary probes are excluded. The fresh miss rate at `5d43b75` is unknown.
- **Visible coverage** Keep actual application routing, keyboard and pointer delivery, rendering, accessibility services, gestures and input methods. The reference suite does not establish that every new API has a visible equivalent.
- **Differences** TextKit 2 Undo differed at 16 of 288 supplementary checkpoints. Offscreen drawing missed a stale highlight. AX press missed a pointer-specific selection fault. Focus and center click differed on caret placement. The reference run logged one priority-inversion warning. The stack included pending text checking and responder resignation. The stack alone cannot establish cause.

To check the recording, use this checkout with `8ef839a` in local Git history.

```sh
./Verification/replay.sh --report Verification/Evidence/8ef839a/a.json
```

The quiet suite at `5d43b75` completed all 741 tests under both Debug schedules, Release, coverage, the explicit SDK check and both sanitizers. The external Tags package completed 21 tests under both schedules. The fresh instrumented build covered 99.38% of library lines. With the same library sources at `4b619fc`, all 17 stress tests passed. The [appearance and drawing checks](../Verification/README.md#check-appearance-and-teardown) matched the 12 recordings in each of four appearances.

The [Swift Testing probes](../Migration.md#diagnose-a-failure) at `5d43b75` verified two intentional failures at the caller and two redacted attachments in both SwiftPM and Xcode. Xcode also recorded two redacted issue descriptions and one priority inversion. The local steps of the [GitHub Actions example](../Migration.md#keep-the-failure-report-in-github-actions) selected both reports. An Xcode runner stall during authentication affected earlier attempts. Only completed runs count.

The [Notebook journeys](../Verification/Integration/README.md) at `8ef839a` passed 41 ordered checkpoints across nine launches and four reopens. They detected all three intentional faults. Xcode reported one priority inversion in the menu and tag editor journey.

### Challenge the new API checks

In a disposable checkout we changed one library behavior at a time. The [consumer tests](../Tests/AppKitTestingTests/ConsumerTests.swift), [callback tests](../Tests/AppKitTestingTests/CallbackTests.swift) and [drawing tests](../Tests/AppKitTestingTests/LabelDrawingTests.swift) passed all 23 tests before and after these 17 changes. Each change failed its targeted assertion. A build error, crash or incomplete run did not count as a detection.

| Area | Temporary changes |
| --- | --- |
| Queries | Take the first duplicate button, label or search field. Ignore the search subrole. |
| Announcements | Drop consecutive duplicates, reverse the order or mix windows. |
| Layout | Treat unknown truncation as false, ignore clipping, intersect full frames, use only width or only height. |
| Glyphs | Always report no truncation or skip the final content and size check. |
| Diagnostics | Disclose a name, identify the wrong target or drop the action history. |

An early test interleaved two windows and missed suppression of adjacent duplicates. The revised test includes consecutive requests and a final distinct message. These checks exercise the library’s own implementation. They are separate from the consumer and reference defect counts.
