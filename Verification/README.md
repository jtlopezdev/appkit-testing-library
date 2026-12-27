# Verifying AppKit interactions

The [hidden driver](../Tests/VerificationTests/HiddenDriver.swift) exercises native controls in unordered windows. The [visible driver](UITests/VisibleDriver.swift) uses XCUITest against the reference app. Each driver must satisfy the same [expected behavior](../Tests/VerificationTests/Contract) at each step. The checks include intermediate selections, focus, action counts and changes to the model.

Start with the [release evidence index](../Releases/README.md), [migration cookbook](../Migration.md) and [Moon Rabbit defect study](MoonRabbit/README.md). See the [0.4.0](../Releases/0.4.0.md#verification), [0.3.0](../Releases/0.3.0.md#verification), [0.2.0](../Releases/0.2.0.md#verification) and [0.1.0](../Releases/0.1.0.md#verification) verification reports for a summary of the release checks. The [full comparison history](#scope-of-the-evidence) identifies the original recordings and their limitations.

## Pair a search test with a keyboard journey

**Hidden component test.** Run `./Verification/test.sh --package-path Examples/Tags --filter submittingASearch`. The [Tags test](../Examples/Tags/Tests/TagsTests/SearchSubmissionTests.swift) types `red`, submits it and selects the last letter before delivering a local reply. It checks that the search field still has focus and the same UTF-16 selection, the result label fits, and feedback was exactly `["Searching for red", "Found red"]`. A second “Found red” would leave the final label unchanged. Recording each update catches it. A later deliberate submission must still work.

**Visible app test.** Keep one journey for the window and menu routing. This example assumes a running test fixture with an empty editor named “Document body”, a second pane and a Find bar that opens empty on ⌘F and closes on Escape. Adapt the names and dismissal key to your app. Run it only in an exclusive desktop session with a disposable document.

```swift
import XCTest

final class FindRoutingTests: XCTestCase {
    @MainActor
    func testFindReturnsTypingToTheOriginalPane() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()
        let editor = app.textViews["Document body"]
        XCTAssertTrue(editor.waitForExistence(timeout: 5))
        editor.click()

        let find = app.searchFields["Find tags"]
        XCTAssertFalse(find.exists)
        app.typeKey("f", modifierFlags: .command)
        XCTAssertTrue(find.waitForExistence(timeout: 2))
        app.typeText("red")
        XCTAssertEqual(find.value as? String, "red")

        app.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(find.waitForNonExistence(timeout: 2))
        app.typeText("x")
        XCTAssertEqual(editor.value as? String, "x")
    }
}
```

Send the text through `app` without clicking Find or refocusing the editor. A broken shortcut fails at the first transition. A different pane stealing focus fails at the last assertion. This is an illustrative UI test for an app target. The Tags package has no running app, and this journey is outside the recorded comparison set.

## Run without using the desktop

Run the following command from the package root on a Mac with Xcode selected and a windowing session.

```sh
make check
```

This runs lint, the library and example tests, a Release build of the tests and a replay. To check just the hidden workflows, run `./Verification/test.sh --filter HiddenDriver`. The [Transmission controller tests](Independent/README.md) are optional and run separately.

`make swiftlint` runs the [strict rule set](../.swiftlint.yml) on the library, tests, verification code and Tags package. The first run needs network access to fetch the checksum-pinned tool in the [Makefile](../Makefile). `make lint` also checks layout with `swift format` and exercises the verification scripts. Keep reference inputs byte-identical when reviewing lint findings.

The recorded [task form](#task-form) assumes Tab cycles between text fields. When Keyboard navigation includes buttons, the deliberate focus defect can route Tab through **Add task**. The quiet driver refuses that action. Record the setting and failure, and use a separate field-only session to reproduce the recordings. The test commands leave keyboard preferences alone.

### Check multiple macOS versions

The [macOS workflow](../.github/workflows/macos.yml) runs the quiet checks on Apple Silicon for pushes to `main` and pull requests. It uses Xcode 26.3 on macOS 15 and 26, and Xcode 27.2 on macOS 27. Each job verifies its runtime and Xcode build. The job summary shows the actual environment, including AppKit’s `isFullKeyboardAccessEnabled` reading, completed tests and replay result. Each system replays all twelve saved foreground recordings.

After the quiet suite, each hosted job runs `make diagnostics` in a disposable consumer. Four nonfatal checks and three throwing requirements must fail at their caller locations with separate redacted attachments. The last requirement checks focus on the original document. It must stop the test before typing into the search field. One resizes a label after measuring it. The attachment must retain the original measurement. Another removes the label and throws an application error. The report must identify the stale target without disclosing the error text. Only the verification result goes into the job summary. Run `./Verification/test-diagnostics.sh --xcode` locally to check Xcode’s result bundle as well.

For an authorized desktop check, choose **Run workflow** and enable the optional XCUITest probe. Each passing job then uses its own hosted Mac’s pointer and keyboard. This establishes desktop readiness for that session only. It does not collect a new paired comparison.

For a fresh comparison, choose the macOS version and enable **Run the desktop probe and full foreground comparison**. This manual option requires English (US), left-to-right layout and the US keyboard. After the quiet suite and probe pass, the same runner executes `make compare`. A successful job saves only `report.json` and its original `report.sha256` as a paired artifact for 14 days. Download each artifact to its own directory.

For a release comparison, resolve the published tag with `git rev-parse <tag>^{commit}` and use that exact commit for two independent jobs per OS. Confirm each report names that revision before grouping results. A matching source subtree or a replay from a newer checkout cannot substitute for that measurement. Order each pair by the report's completion time. Follow [the replay instructions](#compare-saved-reports) to check the reports against the actual Git inputs. Missing Xcode warning counts prevent repeatability verification. A probe alone cannot establish agreement.

If Apple Silicon runners are unavailable for macOS 26, a manual run can select Intel for that job. Record the architecture with the result. Comparing an Intel job with an Apple Silicon job changes both the runtime and the processor.

### Run the sanitizers

The separate [Sanitizers workflow](../.github/workflows/sanitizers.yml) runs on request without operating the desktop. Choose one macOS version. Address Sanitizer runs serially and Thread Sanitizer uses SwiftPM’s default scheduling, as in `make sanitize`. Each job checks the linked runtime and verifies completion against test discovery. Check the job log for the exact OS build, Swift version and any failing assertion.

The workflow selects Xcode 26.3 (17C529) on macOS 15, 26.6 (17F113) on macOS 26 and 27.2 (27B52) on macOS 27. On the hosted macOS 26 image, instrumented startup also failed in [small controls](https://github.com/jtlopezdev/appkit-testing-library/actions/runs/49746803556/job/153248287673) without the library under Xcode 26.3. The foreground comparison still uses 26.3 on both macOS 15 and 26.

### Verify that tests finished

Check for `VERIFIED` and the expected number of completed tests. AppKit can stop a test process before its final assertions even when the exit code is zero. [The test script](test.sh) compares discovery with completion records, including parameterized cases and XCTest results. A missing, skipped or unfinished test fails the check.

### Replay without using the desktop

`make replay` checks one fresh quiet run against [six XCUITest recordings at `32336a8`](Evidence/) and [six at `f70d386`](Evidence/f70d386/). Each set includes two runs per macOS version. It verifies the original SHA-256 manifests against the reports and the current reference inputs. It also checks the recorded Git revision when available. A mismatch requires a fresh comparison. Never regenerate a checksum to accept changed inputs.

The [additional checks](../Tests/VerificationTests/Contract/AlternateInputs.swift) use five fresh fixtures. Replay checks each full quiet workflow against its own expectations and compares the following results with every visible recording. These checks are separate from the 5,165 observations. The original direct inputs and their known differences remain mandatory.

| Output | Fixture | What the new run must show |
| --- | --- | --- |
| `CARET` | Order | Center placement reproduces the edit to the prefilled Note with zero mouse-downs. |
| `WINDOW` | Shortcuts | Command-K produces zero link actions and one interception. |
| `WINDOW` | Revision | Command-Left leaves the Heading caret at 3, records one interception and produces `Log!` on the next edit. |
| `WINDOW` | Label | Focusing Sender selects all five units. Typing `q` replaces them. Require a true window answer for Command-A and one sibling interception. A counted refusal fails even if the caret stays at 1 and the next edit produces `qn`. The mouse override count must still differ, zero here and one in the recording. |
| `LAYERS` | History | After Save, only Current has a pending layer update. Redrawing both indicators produces two blue patches. Using the initial color for the clean layer predicts the recorded blue Current and light Delayed. |

The [indicator test](../Tests/VerificationTests/HiddenHistory.swift) starts with two light patches. It checks that both layers are clean, presses Save once and reads pending display before any further drawing. The prediction applies to these two isolated opaque indicators. It can be wrong if another view triggers a repaint, drawing already happened, the update covers a different region or display is deferred. Keep the actual visible frame as the independent check.

For one release asset, keep the original `report.json` and `report.sha256` together. Run `./Verification/replay.sh --report /path/to/report.json` from the package checkout. This requires the measured Git commit locally. It checks a fresh hidden run against that recording, including the separate probes. It cannot establish repeatability or a fresh visible result.

To check repeatability with the tested commit in the local Git history, run the following command.

```sh
./Verification/replay.sh --pair \
    Verification/Evidence/f70d386/macos-27.0.1-xcode-27.2-a.json \
    Verification/Evidence/f70d386/macos-27.0.1-xcode-27.2-b.json
```

The [previous row-target pair](Evidence/Previous/) at `03fbcdd` used explicit clicks in the contact table and folder outline. The [earlier macOS 27.2.1 recording](Evidence/Previous/macos-27.2.1-xcode-27.2.json) and [original manifest](Evidence/Previous/macos-27.2.1-xcode-27.2.sha256) used default row clicks. Their source revision predates this Git history. A regression test compares the complete decoded proof with the new recordings. Replay requires a version 4 report with the new audit controls and the source of its warning count. Earlier version 3 reports remain historical inputs for the regression test.

### Compare label fit with AppKit drawing

Run `make layout-study` for the full [label checks](../Tests/AppKitTestingTests/LabelDrawingTests.swift). The quiet suite runs a small subset. The drawing check compares each label with itself at a roomy width or, for wrapping, at the same width with ample height and no line limit. It captures two stable reference drawings and compares the nonblank pixel rows. The test fails if a label reported as fully visible draws differently. Narrow and short controls must also change the drawing. Images stay in memory.

| On arm64 macOS 27.3 (26C62) with Xcode 27.3 (27C47) | Cases | Fit and matched | Fit and differed | Did not fit and matched | Did not fit and differed |
| --- | ---: | ---: | ---: | ---: | ---: |
| Single line, 10 strings, 3 font sizes, 4 line-break modes, 13 widths | 1,560 | 552 | 0 | 51 | 957 |
| Wrapped, 4 strings, 2 font sizes, 2 wrapping modes, 3 widths, 4 height and line-limit settings | 192 | 106 | 0 | 0 | 86 |

In **309 single-line cases** the frame was at least as wide as the field’s intrinsic content and the drawing still differed. Replacing the fit check with that width comparison in a disposable build failed at 81, 82 and 84 points for “Result Ready” in 13-point medium system type. Using only the required height for wrapped text missed a one-line limit. The small tests caught both substitutions and passed again after restoring the implementation.

These measurements concern synthetic black text on a white canvas. A difference does not diagnose an ellipsis. A matching set of rows ignores vertical translation, blank space, actual screen updates and sibling occlusion. The 51 conservative cases show why a failed estimate warrants inspection. Keep a visible rendering check when appearance matters. The [Moon Rabbit study](MoonRabbit/README.md) includes a separate visible picker check.

### Check appearance and teardown

`make appearances` repeats replay under four light and dark appearances and checks that the hosted windows, views and controllers are released.

### Check an offscreen fill

`make drawing` checks 32 archive fills per appearance. The [drawing probe](../Tests/VerificationTests/ArchiveDrawing.swift) redraws the full button frame from the host content, then calls `sampleDrawing` for a separate 5 × 5 patch at 10% of the width and half the height. Both classifications must agree with the saved on-screen readings. All 25 pixels must be opaque and in the same color category. The recordings supply comparison values for the same two colors. This does not add fresh visible evidence for four appearances. [Negative controls](../Tests/VerificationTests/ArchiveDrawingTests.swift) include a cover that passes clicks through and a missed invalidation that a forced redraw can conceal.

### Check memory access and threading

`make sanitize` runs the quiet tests under Address Sanitizer and Thread Sanitizer in separate builds. Use `make coverage` for a fresh coverage report.

### Check a local macOS SDK

`make sdk-check SDK=/path/to/MacOSX.sdk` runs the optimized tests and consumer examples. Selecting an SDK leaves the host's AppKit runtime unchanged.

### Interrupt each selection callback

Run the [selection sweep](SelectionSweep.swift) in a Mac windowing session. It uses fresh hidden text views, one at a time. The optional baseline builds the library sources from the supplied trusted checkout and runs only the plain control.

```sh
./Verification/selection-sweep.sh
./Verification/selection-sweep.sh --sampling
./Verification/selection-sweep.sh --viewport
./Verification/selection-sweep.sh --baseline /path/to/0.8.0
```

Start with two identical `🦊é界` spans. Measure the callback order while reading the first one. Intervene just before each callback returns, including the original label lookup, permission checks, accessibility value and selection getters, native ranges and affinity. Require the exact sequence up to the intervention. Move to the other occurrence, add a secondary range or change affinity alone, then return silently. Check the intermediate state, both actual changes, absence of notifications, final state and a fresh read. A fourth trial reasserts the same selection without changing any measured property.

On arm64 macOS 27.3.1 (26C91) with Xcode 27.3 (27C47) and Swift 6.4.4, 0.8.0 accepted all 522 silent returns across the 87 callback positions per engine it reached. The earlier tracking experiment reached 128 positions per engine. Rechecking permissions after window getters increased that to 188. The plain read accepted all 1,128 returns. With the fixture reporting installed changes, all 1,128 threw `.stale`. All 376 unchanged trials succeeded in each configuration. Other builds can take different paths.

**Without a reporting setter.** The `--sampling` build leaves the tracking setter unmodified. It installs getter interruptions only around the ordinary read, inside `sampleSelection(during:)`. Require the same callback path for the uninterrupted read with sampling off and on, with and without a backing layer. Check the prefix on every interrupted read. For an unbacked view, test with and without requesting layout immediately before the intervention. For a backed view, draw offscreen first. Either leave the layer clean or request both layout and redraw. Check the layer’s identity and actual display state when intervening. The reader itself must still return its original snapshot. Evaluate the sampler's two flags independently.

| Engine and initial layout | Range-list changes observed | Affinity-only changes observed | Unchanged cases flagged |
| --- | ---: | ---: | ---: |
| TextKit 1, no layer | 376 / 376 | 0 / 188 | 0 / 188 |
| TextKit 1, no layer, layout pending | 376 / 376 | 0 / 188 | 0 / 188 |
| TextKit 1, clean layer | 376 / 376 | 0 / 188 | 0 / 188 |
| TextKit 1, layer, layout and redraw pending | 376 / 376 | 0 / 188 | 0 / 188 |
| TextKit 2, no layer | 376 / 376 | 188 / 188 | 0 / 188 |
| TextKit 2, no layer, layout pending | 376 / 376 | 0 / 188 | 0 / 188 |
| TextKit 2, clean layer | 376 / 376 | 188 / 188 | 0 / 188 |
| TextKit 2, layer, layout and redraw pending | 376 / 376 | 0 / 188 | 0 / 188 |

These deterministic trials start with nonempty text selections. The same command then checks 40 fresh read-only TextKit 1 views. Hold the text, size and complete glyph layout fixed. Vary the window owner, `wantsLayer` and an earlier call to `sampleDrawing()`. Inspect the real layer before preparation, after preparation and after the intervention. Test a nonempty range, a caret, an affinity change at each and an unchanged reinstallation.

| Window | Backing during intervention | Nonempty range moves caught | Caret moves caught | Caret affinity flips caught |
| --- | --- | ---: | ---: | ---: |
| Owned | None | 1 / 1 | 1 / 1 | 1 / 1 |
| Owned | Layer | 3 / 3 | 3 / 3 | 3 / 3 |
| Borrowed | None | 1 / 1 | 0 / 1 | 0 / 1 |
| Borrowed | Layer | 3 / 3 | 0 / 3 | 0 / 3 |

In each window the three layered conditions used an explicit layer request, the drawing sample, or both. The offscreen drawing sample itself established a backing layer in a previously unbacked view. Observing rectangle invalidations on the backing layer brought detection of nonempty range moves from zero to six across these six trials. All eight nonempty affinity changes went undetected. No unchanged reinstallation was flagged.

The sampler uses the key derived from the public [layer redraw setter](https://developer.apple.com/documentation/quartzcore/calayer/setneedsdisplay%28_%3A%29) without requesting a value. Core Animation supports [arbitrary keys](https://developer.apple.com/library/archive/documentation/Cocoa/Conceptual/CoreAnimation_guide/Key-ValueCodingExtensions/Key-ValueCodingExtensions.html). Apple gives [no general guarantee of KVO delivery](https://developer.apple.com/library/archive/documentation/Cocoa/Conceptual/KeyValueObserving/Articles/KVOBasics.html). A callback prompts a fresh native read. The script checks this measured profile, including the misses. Review any change on a new runtime.

The [Moon Rabbit experiment](MoonRabbit/README.md#sample-without-a-reporting-editor) includes carets, a borrowed window, different layout states and the next edit. It reproduced misses even after complete text layout. A callback count never establishes continuity. The [reporting study](MoonRabbit/README.md#detect-silent-selection-returns) checks the separate tradeoff between reporting movement and reporting every confirmed write.

#### Separate viewport clipping from glyph layout

The [viewport study](SelectionViewport.swift) uses a layer-backed TextKit 1 view with 1,000 identical lines in a scroll view. Keep the viewport at the top. Move between the first two lines, between the first and penultimate lines in either direction or between the last two lines. Also add a secondary range for each pair in document order. The unchanged control reinstalls the same range near the end. Verify each intermediate selection in one editor and repeat with adjacent writes in a fresh editor. Require silent tracking, equal endpoints, the same scroll position and unchanged layout extent through the operation.

| Layout established before sampling | Primary moves seen | Secondary additions seen | Unchanged flagged |
| --- | ---: | ---: | ---: |
| No glyphs | 0 / 4 | 0 / 3 | 0 / 1 |
| Visible rectangle only | 3 / 4 | 2 / 3 | 0 / 1 |
| Whole document | 4 / 4 | 3 / 3 | 0 / 1 |

With only the visible rectangle laid out, both missed changes were confined to the last two lines. With complete glyph layout the same offscreen changes were observable. The sampler never requests full layout to obtain a signal. Forcing layout changes the conditions of the test.

### Stress the editors and tables

`make stress` exercises scoped queries, editing, navigation, interleaved windows, selections and drag paths in Release. Use `make measure` for timing by form size and `make measure-components` for complete component tests.

[QuerySequenceTests](../Tests/AppKitTestingTests/QuerySequenceTests.swift) checks all subsets of eight same-named buttons in both accessibility orders, with a ninth match outside the scope. It also replaces a field between focus and value waits. To require both properties on the same match, resolve the locator once per sample. A single lookup can still span a state change. In the third test a field disables itself while reporting its new value. The matching handle must refuse focus.

Run just these checks with `APPKIT_TESTING_STRESS=1 ./Verification/test.sh -c release --filter QuerySequenceTests`.

### Challenge the comparison

`make stress` also alters simulated traces and requires the comparator to reject each change, including when both drivers report the same wrong result.

### Measure hidden window lifetime

`make measure-windows` compares window retention in plain AppKit and the library. Run it separately from component timing. Check for surviving windows after closure.

### Measure sampled absence

`make sampling` varies how long a warning appears. A warning that comes and goes between two reads can escape detection. If every appearance matters, record the events in the fixture.

## Run with visible input

**These commands use the screen, keyboard and pointer.** Run them only with permission on an exclusive, unlocked Mac configured for XCUITest. Use English (US), left-to-right layout and a US keyboard. Keep private content off screen and leave the keyboard and pointer alone during each run.

1. Run `make desktop-probe` to check two clicks, editing and focus in one task form. Stop if the probe fails or the session is interrupted. A timeout while enabling automation means XCUITest did not start. Resolve any local authentication prompt before beginning a new probe. Do not count an incomplete launch as a comparison.
2. From a clean, committed checkout in the same session, run `make compare`. A successful comparison writes `report.json` and `report.sha256` under `.build/comparisons/run.*/`. Keep them together. Review Xcode warnings locally and keep screenshots, logs and result bundles private.

For keyboard, menus, sheets, saved data and a rendered color sample, see the [Notebook journeys and hands-on checklist](Integration/README.md). The offline build does not open a window. Only the opt-in journey command drives the app. Use the separate [Transmission study](Independent/README.md) for two upstream controllers with in-memory models.

The following focused checks also require the same desktop access. Each runs separately from the full comparison.

### Measure center clicks

`make caret-study` compares visible clicks and edits in 193 text layouts with both local caret placement modes.

### Measure checkbox tracking

`make checkbox-study` compares 504 clicks with ordinary and center-checked checkbox presses. A conservative check can refuse a click that would work.

### Compare fitted controls

`make fitted-study` compares 512 clicks on controls sized to fit their titles. It checks their states during the action and after it returns.

## Compare saved reports

These checks run quietly. Supply the original manifests alongside the reports and have the **actual tested Git commit** available locally. Use independent runs in chronological order within each pair. Keep the revision fixed. Match the full OS build, architecture, Xcode build and Swift compiler within each pair. Strict cross-version review also requires matching architecture and tools across pairs.

### Check whether two comparisons agree

```sh
./Verification/replay.sh --pair first/report.json second/report.json
```

### Compare two macOS major versions

```sh
./Verification/replay.sh --across-os \
  first-os/run1/report.json first-os/run2/report.json \
  second-os/run1/report.json second-os/run2/report.json
```

For example, run the following check on the four `f70d386` recordings made with Xcode 26.3. It should fail at the missing macOS 15 warning counts. Read the [measured differences](#scope-of-the-evidence) before interpreting a passing individual replay.

```sh
./Verification/replay.sh --across-os \
  Verification/Evidence/f70d386/macos-15.8.3-xcode-26.3-a.json \
  Verification/Evidence/f70d386/macos-15.8.3-xcode-26.3-b.json \
  Verification/Evidence/f70d386/macos-26.7.3-xcode-26.3-a.json \
  Verification/Evidence/f70d386/macos-26.7.3-xcode-26.3-b.json
```

Each pair must reproduce on its own OS. The two pairs must come from different macOS major versions. Compare the complete audit alongside the ordered observations and separate probes. A platform-specific result can pass its own specification and still fail strict equality.

An explicit Xcode summary list establishes the warning count, including zero. With Xcode 26.3 (17C529), [the secondary reader](runtime_warnings.py) can recover a positive count when the list is absent. It checks the same completed test and compares the test tree, details and action issues in the original result bundle. The three views describe one run. Contradictions invalidate the evidence. No positive record and no summary list means the count is unknown. A missing count prevents strict pair review.

On the collecting Mac, `python3 -B Verification/warning_stack.py PATH_TO_COMPARISON_DIRECTORY` classifies a warning using the original result bundle. It prints a message hash and selected stack indicators without printing messages, addresses or paths. The same message can have different stacks. Review the original bundle before attributing a cause.

### Check compatibility across recorded environments

Run `make compatibility` with both recorded Git revisions available. This checks all three combinations of macOS versions separately at each revision. `make check` and `make replay` run the same six comparisons using one fresh hidden export. If Git history is unavailable, those two commands report that limitation and check the saved manifests. An explicit compatibility review requires the commits.

To check one combination, run the following command. The same four reports that fail strict review above pass this behavioral check.

```sh
./Verification/replay.sh --compatibility \
  Verification/Evidence/f70d386/macos-15.8.3-xcode-26.3-a.json \
  Verification/Evidence/f70d386/macos-15.8.3-xcode-26.3-b.json \
  Verification/Evidence/f70d386/macos-26.7.3-xcode-26.3-a.json \
  Verification/Evidence/f70d386/macos-26.7.3-xcode-26.3-b.json
```

The [Swift contract](../Tests/VerificationTests/Contract/Compatibility.swift) checks the exact OS build, architecture, Xcode and Swift versions. Each report must satisfy the independent workflow expectations. Within a pair the full proof and audit must match. Across pairs the verifier checks two measured differences before comparing the remaining fields in order.

| Reading | macOS 15.8.3 | macOS 26.7.3 | macOS 27.0.1 |
| --- | --- | --- | --- |
| XCUITest can hit the stepper parent | Yes | No | No |
| External Touch Bar findings on a blank window | 1 | 1 | 0 |
| Required warning evidence per run | Count unavailable | 1 from test results | 1 from the summary |

The arrow hits, changes to the model and quiet refusals to activate steppers and segments must still match. The external finding must agree with the blank control in every audit, including its position after any application buttons. Only that finding and its count on the buttons are set aside in the audit comparison. The verifier checks warning evidence separately and never substitutes zero for an unknown count.

An unmeasured build or a changed reading fails the [compatibility checks](../Tests/VerificationTests/CompatibilityTests.swift). A match does not establish strict parity, isolate an OS effect when tools differ, or record new foreground behavior.

## Scope of the evidence

See [foreground runs at the 0.3.0 tag](../Releases/README.md#foreground-runs-at-the-030-tag) for the published revision, including an incomplete launch and the commands for checking the saved reports. The default replay matrix below retains its two original input revisions.

Twelve independent Apple Silicon comparisons covered [`32336a8`](https://github.com/jtlopezdev/appkit-testing-library/commit/32336a8a072022621f17b7bacc2054a7eeaa40f3) and [`f70d386`](https://github.com/jtlopezdev/appkit-testing-library/commit/f70d386066e11f8c44c74c2c32d086a100c01e2d). Both sets used English (US), left-to-right layout and US keyboard input. Each comparison launched the reference app 149 times, including nine extra editing histories and two audit controls. The 1,788 launches exclude the separate desktop probes.

In every run, both drivers matched **5,165 ordered observations** across 17 workflows, including repeated checks. All 121 injected defects changed at least one reading. These counts describe the same cases repeated on each runner. On each OS, the later reports match the earlier reports in every field except completion date and Git revision. Strict repeatability requires two reports from the same revision.

| macOS and build | Xcode and Swift | `32336a8` | `f70d386` | Runtime warnings per run | Strict pair review |
| --- | --- | --- | --- | --- | --- |
| 15.8.3 (24H241) | 26.3 (17C529), 6.2.4 | [A](https://github.com/jtlopezdev/appkit-testing-library/actions/runs/49655431431/job/152976875573), [B](https://github.com/jtlopezdev/appkit-testing-library/actions/runs/49655467036/job/152985776423) | [A](https://github.com/jtlopezdev/appkit-testing-library/actions/runs/49716689288/job/153150042622), [B](https://github.com/jtlopezdev/appkit-testing-library/actions/runs/49716693109/job/153150064335) | Unknown | Blocked by missing counts |
| 26.7.3 (25G342) | 26.3 (17C529), 6.2.4 | [A](https://github.com/jtlopezdev/appkit-testing-library/actions/runs/49655444453/job/152966814064), [B](https://github.com/jtlopezdev/appkit-testing-library/actions/runs/49655480436/job/152968660610) | [A](https://github.com/jtlopezdev/appkit-testing-library/actions/runs/49716689288/job/153150042689), [B](https://github.com/jtlopezdev/appkit-testing-library/actions/runs/49716693109/job/153150064643) | 1 from the result bundle | Passed |
| 27.0.1 (26A434) | 27.2 (27B52), 6.4.2 | [A](https://github.com/jtlopezdev/appkit-testing-library/actions/runs/49655456698/job/152939463560), [B](https://github.com/jtlopezdev/appkit-testing-library/actions/runs/49655490427/job/152939592269) | [A](https://github.com/jtlopezdev/appkit-testing-library/actions/runs/49716693109/job/153150064885), [B](https://github.com/jtlopezdev/appkit-testing-library/actions/runs/49716689288/job/153150042264) | 1 from the summary | Passed |

A and B follow completion time within each pair. On macOS 27 at `f70d386`, [run 49716693109](https://github.com/jtlopezdev/appkit-testing-library/actions/runs/49716693109) finished before [run 49716689288](https://github.com/jtlopezdev/appkit-testing-library/actions/runs/49716689288).

**No pair of systems passed strict cross-version review.** Across 15 and 26 the only difference in the proof was the [stepper parent hit test](#schedule). Across 26 and 27 the proofs matched but the toolchains and [blank-window findings](#invoice-archive) differed. The separate Touch Bar finding appeared on 15 and 26 and was absent on 27. [Regression tests](../Tests/VerificationTests/RecordedRuntimeTests.swift) check these distinctions. Quiet replay cannot establish how a new runtime handles a click.

At `32336a8`, the four positive warnings shared a priority-inversion message. Symbol lookup on each collecting Mac resolved 60 of 68 frames on 26 and 65 of 71 on 27, including pending text checking and `resignFirstResponder`. The stack establishes neither cause nor impact.

### Quiet migration checks

Run `./Verification/test.sh --filter MigrationEvidenceTests` for [five component fixtures](../Tests/VerificationTests/MigrationEvidenceTests.swift). Each checks a healthy control and changes one behavior at a time. The weaker check must still pass. The test then requires the specific changed outcome, so an unrelated error cannot count as detecting the defect.

| Fixture | What still passed | Observation that distinguished the defect | Defects |
| --- | --- | --- | ---: |
| Search completion | Same field name and value | Original handle became stale after replacement on the next queue turn | 1 |
| Resize while editing | Original field kept focus | Native UTF-16 range collapsed and the next edit appended | 1 |
| Two windows with the same Save buttons | Correct feedback and same ordered messages in the intended window | Wrong row, wrong window’s model, extra announcement to the other window or wrong priority | 4 |
| Neighboring labels | Both labels individually fit without clipping | One point of overlap instead of touching edges | 1 |
| Minimum width | The exact 124-point request succeeded | A 123-point request exposed the lowered minimum | 1 |

On arm64 macOS 27.3 (26C62), Xcode 27.3 (27C47), Swift 6.4.4, all five healthy controls and eight changed cases produced the expected observations in this checkout. These quiet results measure which local assertions distinguish the defects. They are excluded from the 121 reference defects below.

See the [paired results](#migration-comparison-results) for what a separate XCUITest could distinguish on the same Mac.

### Compare the migration fixtures with XCUITest

`./Verification/Migration/check.sh` repeats the hidden tests and builds an independent application and UI test bundle without launching them. The [app](Migration/MigrationApp.swift) and the component tests share [the controls](../Tests/VerificationTests/MigrationFixtures.swift). The application has no dependency on AppKitTesting. Its project settings come from a disposable copy of the reference project. This study leaves the original comparison inputs and reports untouched.

**Only in an authorized, exclusive, unlocked desktop session**, run `./Verification/Migration/check.sh --visible`. The command includes `make desktop-probe`. If that succeeds, [XCUITest](Migration/MigrationTests.swift) launches a fresh app for each of the 13 cases. It types the next character without refocusing, clicks Save in the named row of the intended window and measures the accessibility frames of the labels and window. For Save, an instrumented window title exposes the resulting records and every outgoing request. A visible “Saved” label alone cannot establish either. The app never posts announcements.

The [checker](Migration/validate.py) requires all five hidden tests with the exact arguments and all five visible control readings. It checks that Xcode exported a single observation attachment from `MigrationTests/testMigration()` without a failure flag. It counts a changed visible reading only if it matches the predicted effect. A reading identical to the healthy one is a visible miss. For labels the assertion measures positive overlap. A smaller gap still passes. Other readings, an incomplete trace, a failed launch or skipped tests are inconclusive. Keep logs, result bundles and screenshots in the ignored directory printed by the script.

### Migration comparison results

**Both drivers caught seven of the eight defects. Only the component check caught the one-point view overlap.** This [local development run](Migration/macos-27.3-xcode-27.3.json) on 17 December 2026 used arm64 macOS 27.3 (26C62), Xcode 27.3 (27C47) and Swift 6.4.4. All five healthy controls and eight mutations completed in both drivers. XCUITest launched 13 fresh app instances. The probe had zero runtime warnings. Xcode reported one thread-priority warning during the comparison.

| Fixture | Foreground observation | Both | Visible only | Hidden only | Neither |
| --- | --- | ---: | ---: | ---: | ---: |
| Search completion | Typing `x` replaced the selection in the control case. The replacement field still contained `blue`. | 1 | 0 | 0 | 0 |
| Resize while editing | Typing `x` yielded `bluex` after the selection collapsed. | 1 | 0 | 0 | 0 |
| Two windows with Save buttons | Feedback still said “Saved”. The instrumented title revealed a wrong record, wrong window’s model, extra destination or wrong priority. | 4 | 0 | 0 | 0 |
| Neighboring labels | The accessibility rectangles had zero intersection in both cases. | 0 | 0 | 1 | 0 |
| Minimum width | Both windows started at 124 points. Only the changed one shrank to 123. | 1 | 0 | 0 | 0 |
| **Total defects** | | **7** | **0** | **1** | **0** |

For the two 100-point label views, both `textLayout.isFullyVisible` readings remained true. When the view frames touched, the native `accessibilityFrame()` readings and XCUITest both showed a two-point gap. Moving one view left by a point made `overlaps(_:)` true while both accessibility readings still showed a one-point gap. The report records the intersection width. The gap was logged separately. A test requiring a particular gap could detect the movement, but a check for positive intersection missed it. Neither establishes whether a glyph was obscured.

These are different ways to observe a defect. The hidden test checks the original field’s identity. The foreground test observes where the next character goes. The four Save checks need the instrumented model and requests. They say nothing about VoiceOver delivery. Keep these eight defects separate from the 0.3.0 release and the reference workflows below.

The [input manifest](Migration/macos-27.3-xcode-27.3.inputs) records the toolchain and 29 files sampled before the run and checked again at completion. The run used an uncommitted working copy. All 29 files match [the snapshot at `5445fce`](https://github.com/jtlopezdev/appkit-testing-library/tree/5445fce0c80f1371520bcb25805e8821417243ad). To check that snapshot, run `tail -n +8 Verification/Migration/macos-27.3-xcode-27.3.inputs | shasum -a 256 -c -` at its repository root. During review we strengthened the attachment check in `validate.py` and reprocessed the original Xcode export. It reproduced the report byte for byte. The drivers, fixtures and original manifest are unchanged.

Two earlier attempts were inconclusive. The first probe timed out enabling UI automation. After authorization the probe passed, but the healthy Save check found zero buttons by explicit label. The fixture sets native button titles, as in the [Notebook journey](Integration/README.md#hosted-foreground-run). We changed only the XCUITest query to use the title within each window and the named row, kept the exact match counts and reran the probe and all 13 cases from the start.

### Defects caught by workflow

Each row counts the same faults once across the twelve recordings. Both drivers had to reproduce the specified change from a healthy baseline. The table excludes the separate routing, pointer, native activation and editor probes.

[Moon Rabbit](MoonRabbit/README.md#measured-result), [Transmission](Independent/README.md#hosted-controller-results) and the [migration fixtures](#migration-comparison-results) have separate paired results. The [Notebook journeys](Integration/README.md#hosted-foreground-run) use only the visible driver. A missing comparison cannot establish that the other driver missed a defect.

| Workflow | Healthy checkpoints | Both | Visible only | Hidden only | Neither | Observations per driver |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| [Task form](#task-form) | 29 | 11 | 0 | 0 | 0 | 249 |
| [Space picker](#space-picker) | 36 | 7 | 0 | 0 | 0 | 288 |
| [Notification settings](#notification-settings) | 34 | 6 | 0 | 0 | 0 | 238 |
| [Invoice archive](#invoice-archive) | 27 | 7 | 0 | 0 | 0 | 216 |
| [Draft editor](#draft-editor) | 157 | 8 | 0 | 0 | 0 | 477 |
| [Document transfer](#document-transfer) | 51 | 8 | 0 | 0 | 0 | 459 |
| [Schedule](#schedule) | 28 | 5 | 0 | 0 | 0 | 168 |
| [Order form](#order-form) | 39 | 7 | 0 | 0 | 0 | 312 |
| [Button shortcuts](#button-shortcuts) | 29 | 6 | 0 | 0 | 0 | 203 |
| [Contact search](#contact-search) | 36 | 6 | 0 | 0 | 0 | 252 |
| [Frame gallery](#frame-gallery) | 47 | 7 | 0 | 0 | 0 | 376 |
| [Revision editor](#revision-editor) | 40 | 6 | 0 | 0 | 0 | 280 |
| [Shipping label](#shipping-label) | 38 | 9 | 0 | 0 | 0 | 380 |
| [Cost estimate](#cost-estimate) | 54 | 7 | 0 | 0 | 0 | 432 |
| [Parts inventory](#parts-inventory) | 39 | 8 | 0 | 0 | 0 | 351 |
| [Caption history](#caption-history) | 36 | 6 | 0 | 0 | 0 | 252 |
| [Shift roster](#shift-roster) | 29 | 7 | 0 | 0 | 0 | 232 |
| **Total defects** | | **121** | **0** | **0** | **0** | **5,165** |

`make compare` prints `FAULTS` for each workflow before validating the full comparison. A miss matches the healthy prefix at the specified stopping point. Missing, duplicate, malformed or unexpected observations and invalid healthy controls count as unassessed. The summary cannot turn a failing comparison into a passing one. `make replay` prints these counts for fresh hidden observations against the first saved visible run and verifies all recordings separately.

Nine additional editor runs check how focus and text layout affect Undo. The two paths differed on 16 of 288 supplementary TextKit 2 observations. These checks are outside the totals above.

### What one result would miss

Of the 116 faults that reached a sampled result message, 48 left it unchanged. Five more stopped before that message. Test the effect of each action while it is observable.

| Workflow | Sampled key | Changed | Unchanged | Unreached |
| --- | --- | ---: | ---: | ---: |
| Task form | `feedback` | 4 | 2 | 5 |
| Space picker | `press.outcome` | 3 | 4 | 0 |
| Notification settings | `preview.final` | 2 | 4 | 0 |
| Invoice archive | `inside.status` | 5 | 2 | 0 |
| Draft editor | `draft.saved` | 5 | 3 | 0 |
| Document transfer | `queue.outcome` | 6 | 2 | 0 |
| Schedule | `schedule.receipt` | 4 | 1 | 0 |
| Order form | `confirm.result` | 5 | 2 | 0 |
| Button shortcuts | `click.effect` | 2 | 4 | 0 |
| Contact search | `contact.open` | 4 | 2 | 0 |
| Frame gallery | `compare.comparison` | 1 | 6 | 0 |
| Revision editor | `revision.receipt` | 4 | 2 | 0 |
| Shipping label | `label.receipt` | 7 | 2 | 0 |
| Cost estimate | `estimate.receipt` | 3 | 4 | 0 |
| Parts inventory | `ship.receipt` | 4 | 4 | 0 |
| Caption history | `history.receipt` | 4 | 2 | 0 |
| Shift roster | `roster.receipt` | 5 | 2 | 0 |
| **All** | | **68** | **48** | **5** |

## What to assert in each workflow

### Task form

Check the label, role and enabled state before pressing Add. Verify exactly one submission and the destination of the next keystroke.

When Keyboard navigation includes buttons, Shift-Tab in the `wrongFocus` case can move focus to **Add task**. The next Tab can stop the quiet run with `.unsupported` because the button needs visible window routing. Record the setting and the failure. Keep the original expected values.

The Pin test requests the checkbox midpoint. It checks mouse-down count, control state and action feedback. It does not record where the click landed. A default click can target a different point.

### Space picker

Compare accessible and native selection, then check which record opens. A working accessibility press can hide a broken mouse handler.

### Notification settings

The hidden test presses an accessible button. XCUITest double-clicks the preview. Both check the result, but only the visible path exercises the gesture recognizer. For a switch, check both its displayed state and the saved preference.

### Invoice archive

Check the invoice ID and the highlight after releasing inside and outside the button. XCUITest also samples the displayed color.

The driver audits a blank window and a deliberately unnamed button first. A single empty, hittable, childless Touch Bar outside the window can appear on the blank control. All 16 application audits must match the blank control's exact supplementary finding. A lost Archive label must produce its own button finding after the seeded drag. Duplicate findings, unexpected controls, changes of scope or a missed defect fail verification.

### Draft editor

Check the UTF-16 selection before replacing an emoji or a decomposed accent. Verify that the review action receives the updated text exactly once.

### Document transfer

Two folders can have the same name. Check the complete path and the IDs of the queued documents.

On the hosted macOS 27.0.1 image, a hittable row could receive its default click outside every column. In [the focus study](https://github.com/jtlopezdev/appkit-testing-library/actions/runs/49621839423/job/152818978670), the document table kept focus. Down changed the selected documents. All 12 default trials and all 12 trials with an extra 350 ms delay queued E5 to Work. All 12 explicit row-midpoint trials preserved the document selection and matched the expected result for the healthy, blocked and wrong-folder cases. The reference driver now targets the midpoint of this row. It makes no claim about default click targeting.

### Schedule

Verify the mixed checkbox state, radio choice and resulting receipt. Only use a visible test to activate a stepper or segmented control.

The parent stepper's hit test is separate from its arrows and their effects. The [macOS 15 control](https://github.com/jtlopezdev/appkit-testing-library/actions/runs/49621293352/job/152890897498) found a hittable parent on arm64 macOS 15.8.3 (24H241), Xcode 26.3 (17C529) and Swift 6.2.4. The [contract](../Tests/VerificationTests/Contract/ScheduleContract.swift) requires true on that exact tuple, including the Swift build. Other configurations retain the original false expectation. All child, action and value checks still apply. The strict cross-version check compares the actual Boolean.

### Order form

After an invalid quantity, check the warning and which field receives the next key. Correct the value and verify a single commit on Tab.

### Button shortcuts

A direct key equivalent can reach a button even when a parent view intercepts the shortcut in the app. Check menu and application routing in a visible test.

#### Return can reach the button with a different committed value

A button can receive Return while a field is still editing. In the reference app, the field committed first. Check which value the action actually saved.

### Contact search

When an older reply arrives last, check the ID of the opened record. A stale ID can survive a correct preview and selection.

The [contact study](https://github.com/jtlopezdev/appkit-testing-library/actions/runs/49628029176/job/152841143788) on macOS 27.0.1 found that Search kept focus after a default click outside both data columns. An extra 350 ms delay left the same failure. The reference driver clicks the row midpoint inside the second column. All 12 midpoint trials correctly distinguished a healthy contact, a wrong preview and a stale ID. Check the actual column geometry before choosing an input point in another table.

### Frame gallery

Verify modified clicks, selection and the frame that opened. This view reads click counts from its own mouse handlers.

### Caption history

TextKit 2 can restore the expected text on Undo while leaving a different selection or skipping a notification in a hidden editor. Check the next edit and the preview.

### Revision editor

A missed navigation key can change only an intermediate selection. Assert the range before typing, even if the final published text looks right.

### When the visible test passed and the comparison failed

A successful XCUITest can still export an unexpected selection, a missed click or an unchanged field. Suggestions and completion windows can affect delivery. Check the comparison result as well as the test result.

If the comparison rejects the driver observations, look for `DIAGNOSTIC` before the first failure message. Each driver is checked against the specification. The summary counts changed positions and affected scenarios. A missing or reordered step can shift later positions. Inspect the structure first when a trace is marked `malformed`. The `native` count covers the separate stepper and segmented control checks.

An `indistinguishable` fault has the same ordered readings as the corresponding prefix of that driver's healthy run. A trace with an absent, duplicated or malformed counterpart is `unassessed`. The diagnostic summary covers only these checks. It cannot certify the other probes or replace a passing report.

### Shipping label

Check the caret position, resulting edit and exact stored text. Two visually identical labels can contain different Unicode sequences.

### Cost estimate

Compare the amounts in the model after each keystroke. A correct final total can hide an update that arrived before the field committed.

### Parts inventory

Home and End can scroll while preserving selection. Check the settled viewport, selected record and remaining stock separately from the shipment receipt.

### Shift roster

Check the preview during a drag and the resulting assignment on release. A locked shift should remain unchanged. The driver anchors the nominal points to the window. Compare the exact motion and release positions, mouse counts and application effects. A drag between accessibility frames can land elsewhere.
