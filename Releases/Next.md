<!--
SPDX-FileCopyrightText: 2026 AppKitTesting contributors
SPDX-License-Identifier: MPL-2.0
-->

# Development build · 1e5c6eb

**In the Moon Rabbit study at `1e5c6eb`, the component tests missed two of seven defects that XCUITest caught.** Both required the running app. Keep ⌘F and a check that the first line typed after Escape reaches the original terminal. All five shared checks failed on their intended defect. See the [observations](../Verification/MoonRabbit/1e5c6eb.json), [drivers and instrumentation](../Verification/MoonRabbit/README.md) and [migration cookbook](../Migration.md).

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
- `AnnouncementRecorder` provides a window callback and preserves duplicate requests. It cannot intercept system posts or verify speech.

## Text fit

In [1,752 offscreen checks](../Verification/README.md#compare-label-fit-with-appkit-drawing), all 658 cases reported as fully visible matched the reference drawing. The estimate was conservative in 51 cases. In 309 single-line cases, the frame met or exceeded the intrinsic width while the drawing differed. Keep the fit assertion and a visible test for exact appearance.

## Verification

Both fresh comparisons used the same clean commit, `1e5c6eb`, on Apple Silicon, macOS 27.3 (26C62), Xcode 27.3 (27C47) and Swift 6.4.4. This is a development build. See [release evidence](README.md) for the two released versions.

- **Fresh comparisons** [Run A](../Verification/Evidence/1e5c6eb/a.json) and [run B](../Verification/Evidence/1e5c6eb/b.json) each matched 5,165 ordered observations per driver across 17 workflows. Both passed strict same-revision review, including the separate probes. Each run rejected 77,838 altered exports and 13,121 altered supporting checks.
- **Replay** New hidden runs matched the 12 recordings from `32336a8` and `f70d386`, both pairs from the original release tags and [the earlier comparison at `8ef839a`](../Verification/Evidence/8ef839a/a.json). All six compatibility checks passed. Strict cross-version review still failed on missing macOS 15 warning counts and the different tools used on macOS 26 and 27.
- **Defects** Both drivers caught all 121 injected defects in the reference workflows. Visible only 0, hidden only 0, neither 0. Each case counts once. The Moon Rabbit study above and the supplementary probes are separate.
- **Visible coverage** Keep application routing, keyboard and pointer delivery, rendering, accessibility services, gestures and input methods. The reference workflows do not exercise every new API.
- **Differences** TextKit 2 Undo differed at 16 of 288 supplementary checkpoints. Offscreen drawing missed a stale highlight. AX press missed a pointer-specific selection fault. Focus and center click differed on caret placement. Each reference run logged one priority inversion. Both stacks included pending text checking and responder resignation. The stacks alone cannot establish cause.

To check both recordings, run this from a checkout with `1e5c6eb` in local Git history.

```sh
./Verification/replay.sh --pair Verification/Evidence/1e5c6eb/a.json Verification/Evidence/1e5c6eb/b.json
```

### Additional checks

Swift’s API digester found no breaking changes against 0.1.0 or 0.2.0. The new symbol graph retained all 181 public symbols from 0.1.0 and all 182 from 0.2.0.

All 741 quiet tests completed under serial Debug, default scheduling, Release, coverage, the explicit SDK check and both sanitizers. The external Tags package completed 21 tests under both schedules. The fresh instrumented build covered 99.38% of library lines. All 17 stress tests passed. The [appearance and drawing checks](../Verification/README.md#check-appearance-and-teardown) matched the 12 recordings in each of four appearances.

Both [Swift Testing probes](../Migration.md#diagnose-a-failure) verified two intentional failures at the caller and two redacted attachments. Xcode also recorded two redacted issue descriptions and one priority inversion. The local steps of the [GitHub Actions example](../Migration.md#keep-the-failure-report-in-github-actions) selected both reports.

The [Notebook journeys](../Verification/Integration/README.md) passed 41 ordered checkpoints across nine launches, including four reopens. They detected all three intentional faults. Xcode reported one priority inversion in the menu and tag editor journey. The [Moon Rabbit study](../Verification/MoonRabbit/README.md) recorded one priority inversion in the hidden test and zero visible runtime warnings.

Earlier attempts on other revisions timed out while Xcode waited for local UI automation authentication. They ran no visible tests and contributed no results. Both reference runs above and the application studies completed after authentication.

### Challenge the new API checks

In a disposable checkout of `1e5c6eb`, we changed one library behavior at a time. The [consumer tests](../Tests/AppKitTestingTests/ConsumerTests.swift), [callback tests](../Tests/AppKitTestingTests/CallbackTests.swift) and [drawing tests](../Tests/AppKitTestingTests/LabelDrawingTests.swift) passed all 23 tests before and after these 17 changes. Each change failed its targeted assertion. A build error, crash or incomplete run did not count as a detection.

| Area | Temporary changes |
| --- | --- |
| Queries | Take the first duplicate button, label or search field. Ignore the search subrole. |
| Announcements | Drop consecutive duplicates, reverse the order or mix windows. |
| Layout | Treat unknown truncation as false, ignore clipping, intersect full frames, use only width or only height. |
| Glyphs | Always report no truncation or skip the final content and size check. |
| Diagnostics | Disclose a name, identify the wrong target or drop the action history. |

An early test interleaved two windows and missed suppression of adjacent duplicates. The revised test includes consecutive requests and a final distinct message. These checks exercise the library’s own implementation. They are separate from the consumer and reference defect counts.
