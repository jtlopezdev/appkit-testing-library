<!--
SPDX-FileCopyrightText: 2026 AppKitTesting contributors
SPDX-License-Identifier: MPL-2.0
-->

# Development evidence for 0.3.0

These measurements identify the development commits they exercised. For the exact tagged revision, see the [published 0.3.0 report](https://github.com/jtlopezdev/appkit-testing-library/releases/tag/0.3.0).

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
- `failureReport()` captures focus, state, frames, clipping and recent interaction attempts while omitting fixture strings. Use `failureReport(for: field)` to identify the target by row number. The optional [Swift Testing helper](https://github.com/jtlopezdev/appkit-testing-library/blob/0.3.0/Examples/Tags/Tests/TagsTests/ExpectUI.swift) attaches this report for a false or throwing check.
- `AnnouncementRecorder` provides a window callback and preserves duplicate requests. It cannot intercept system posts or verify speech.

## Text fit

In [1,752 offscreen checks](../Verification/README.md#compare-label-fit-with-appkit-drawing), all 658 cases reported as fully visible matched the reference drawing. The estimate was conservative in 51 cases. In 309 single-line cases, the frame met or exceeded the intrinsic width while the drawing differed. Keep the fit assertion and a visible test for exact appearance.

## Verification

### Fresh foreground comparisons

In the 17 reference workflows, **both drivers caught all 121 injected defects**. Visible only 0, hidden only 0, neither 0. Each run matched 5,165 ordered observations per driver. The rows below exercise the same cases. Keep these counts separate from Moon Rabbit and the supplementary probes.

| Development commit | Original recordings | Apple Silicon environment |
| --- | --- | --- |
| `ed047db` after review | [A](../Verification/Evidence/ed047db/a.json) and [B](../Verification/Evidence/ed047db/b.json) | macOS 26.7.3 (25G342), Xcode 26.3 (17C529), Swift 6.2.4 |
| `1e5c6eb` before review | [A](../Verification/Evidence/1e5c6eb/a.json) and [B](../Verification/Evidence/1e5c6eb/b.json) | macOS 27.3 (26C62), Xcode 27.3 (27C47), Swift 6.4.4 |

Both the [first](https://github.com/jtlopezdev/appkit-testing-library/actions/runs/50074870811) and [second](https://github.com/jtlopezdev/appkit-testing-library/actions/runs/50074864440) hosted runs passed the desktop probe and full comparison. Strict repeatability passed within each pair, including the separate probes. Each run rejected 77,838 altered exports and 13,121 changes to supporting checks. Each full run logged one priority inversion. The stacks included pending text checking and responder resignation. They cannot establish a cause. Xcode did not report warning counts for the shorter hosted desktop probes.

To compare a fresh hidden run with both recordings, use a checkout with `ed047db` in local Git history. This command also checks the original manifests.

```sh
./Verification/replay.sh --pair Verification/Evidence/ed047db/a.json Verification/Evidence/ed047db/b.json
```

Earlier attempts on other revisions timed out awaiting local UI automation authentication. They ran no visible tests and contributed no results.

### Replay and limits

The [macOS 15, 26 and 27 checks](https://github.com/jtlopezdev/appkit-testing-library/actions/runs/50074842859) for `ed047db` each matched all 12 recordings from `32336a8` and `f70d386` and passed the six compatibility comparisons. Fresh local hidden runs also matched each original [release pair](README.md) and the [recording at `8ef839a`](../Verification/Evidence/8ef839a/a.json). Strict cross-version review still fails on missing macOS 15 warning counts and different tools on macOS 26 and 27.

TextKit 2 Undo differed at 16 of 288 supplementary checkpoints. Offscreen drawing missed a stale highlight. AX press missed a pointer-specific selection defect. Focus and center click differed on caret placement. Keep visible checks for application routing, keyboard and pointer delivery, rendering, accessibility services, gestures and input methods. The reference workflows do not exercise every new API.

### After review

A later accessibility sibling could rename a label or text view, withdraw access, change enabled state or remove the element from accessibility. All eight [regression cases](../Tests/AppKitTestingTests/CallbackTests.swift) failed on `e937280` and passed on `ed047db`. Layout now rechecks identity and access after the entire traversal. Other fixes catch changed label sizing options and edits to a reused TextKit exclusion path.

- **Moon Rabbit** The [hidden study at `ed047db`](../Verification/MoonRabbit/ed047db.json) reproduced the eight component rows. The three original tests and two cookbook tests passed. Each of these three Xcode runs logged one priority inversion. The last visible Moon Rabbit comparison was at `1e5c6eb`.
- **Development checks** On the macOS 27.3 system above, `ed047db` passed all 746 tests in serial Debug, default scheduling, Release, coverage, the explicit SDK build and both sanitizers. Tags passed 21/21 tests per schedule. The 17 stress checks passed. The [appearance and drawing checks](../Verification/README.md#check-appearance-and-teardown) matched all 12 recordings in each of four appearances.
- **Diagnostics** [SwiftPM and Xcode](https://github.com/jtlopezdev/appkit-testing-library/blob/0.3.0/Migration.md#diagnose-a-failure) each recorded two deliberate failures at the caller with two redacted attachments. Xcode logged one priority inversion. The probe rejects an incomplete run, an extra issue, a wrong caller or two headings in one report.
- **Compatibility** Swift’s API digester found no breaking changes. The symbol graph retained all 181 public symbols from 0.1.0 and all 182 from 0.2.0.
- **Further tests** At `53140e8`, four new tests cover editing, focus, virtual geometry and inconsistent glyph ranges. Library sources, reference fixtures and drivers match `ed047db`. All 750 tests passed under Address Sanitizer, Thread Sanitizer, the explicit SDK build and coverage. Line coverage reached 99.50% for the library.

### Challenge the new API checks

In a disposable checkout of `53140e8`, all 46 [consumer](../Tests/AppKitTestingTests/ConsumerTests.swift), [callback](../Tests/AppKitTestingTests/CallbackTests.swift), [label fit](../Tests/AppKitTestingTests/LabelFitTests.swift) and [drawing](../Tests/AppKitTestingTests/LabelDrawingTests.swift) tests passed before and after these 30 isolated changes. Each change failed a targeted assertion. Crashes, build errors and incomplete runs did not count. These checks exercise the library itself.

| Area | Count | Temporary changes |
| --- | ---: | --- |
| Queries | 4 | Take the first duplicate button, label or search field. Ignore the search subrole. |
| Announcements | 3 | Drop consecutive duplicates, reverse the order or mix windows. |
| Layout | 9 | Report unknown truncation as false, ignore clipping, intersect full frames, use only width or only height, ignore cell style, borrow a virtual button’s host frame, allow editable fields or skip the final position check. |
| Callbacks | 5 | Ignore changes to access, name, enabled state, accessibility exposure or focus. |
| Glyphs | 6 | Always report no truncation. Skip the final confirmation. Ignore changes to exclusion shape, layout manager identity, attributed text or truncated ranges. |
| Diagnostics | 3 | Disclose a name, identify the wrong target or drop the action history. |

An early interleaved test missed suppression of adjacent duplicates. The revised test includes consecutive requests and a final distinct message. Earlier challenges caught 17 changes at `1e5c6eb` and 25 at `ed047db`.

<details>
<summary>Additional checks at <code>1e5c6eb</code></summary>

All 741 quiet tests completed in serial Debug, default scheduling, Release, coverage, the explicit SDK check and both sanitizers. Library line coverage was 99.38%. Both Tags schedules, all 17 stress tests and the four-appearance checks passed. The [GitHub Actions example](../Migration.md#keep-the-failure-report-in-github-actions) selected both diagnostic reports locally.

The [Notebook journeys](../Verification/Integration/README.md) passed 41 ordered checkpoints across nine launches, including four reopens. They detected all three intentional faults. Xcode reported one priority inversion in the menu and tag editor journey. The [Moon Rabbit study](../Verification/MoonRabbit/README.md) recorded one priority inversion in the hidden test and zero visible runtime warnings.

</details>
