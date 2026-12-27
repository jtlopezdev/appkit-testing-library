<!--
SPDX-FileCopyrightText: 2026 AppKitTesting contributors
SPDX-License-Identifier: MPL-2.0
-->

# Migrating AppKit tests

## Choose what to migrate

Keep the old test until both versions pass on healthy code and catch the same deliberate defect. Use one mutation at a time in a disposable copy. Count a crash, skipped assertion or incomplete run as inconclusive. Check the [workflow results](Verification/README.md#defects-caught-by-workflow) for measured cases and [release evidence](Releases/README.md) for the tested revisions.

| Interaction | What a passing component test establishes | What can still break | Test to retain |
| --- | --- | --- | --- |
| Unique role and name query | Exactly one exposed match in the requested scope | Missing children, another window or a replacement control | App accessibility audit and focus journey |
| Resize | Exact hosted size or the observed negotiated size | Frames below the minimum, live window behavior | [Detached boundary cases](#choose-a-size-contract) and a real window drag |
| Text layout and overlap | Estimated fit, ancestor clipping and pairwise frame intersection | Overlays, actual ellipses, contrast and scaling | Rendered picker at critical widths |
| Badge or image | The accessible label and [sampled offscreen fill](README.md#check-what-a-badge-draws) follow the model | Missed redraw, stale icon, tint or tab placement | Image pixels and real tab strip |
| Native press, switch or slider | One local request and the state and model changes you assert | A pointer miss or wrong persisted preference | Click or drag, then reopen settings |
| Accessibility press or custom actions | Local Press handler result or exposed action names | Named action invocation and assistive navigation | VoiceOver action menu and activation |
| Custom mouse handlers | Direct down, drag and up callbacks at chosen positions | Timing, tracking, window interception or gestures | Real drag and double-click |
| Focus, caret and selection | Local responder and primary UTF-16 selection at each read | Click insertion point, pane restoration, Command-A | Click, replace text and dismiss Find |
| Keys, text input and undo | Local editing commands or a Unicode commit and the observed effects | Keyboard layout, composition, Undo grouping | Input method, Tab order and Command-Z |
| [Key equivalent](#choose-a-shortcut-test) | One button, responder or hidden window's answer and effect, or a detached menu item's dispatch | Application routing or a field left uncommitted | Shortcut from the actual editing context |
| Table or outline | Native and accessible row counts, selections and mounted rows | Wrong record after filtering, offscreen rows | Scroll, select and open the record |
| Delayed update or removal | Sampled state, count, absence or scheduling gap | Transients between reads, late replies or slow drawing | Out-of-order completion test and visible progress |
| [Overlapping requests](README.md#answer-requests-out-of-order) | Which individual callback ran, observed changes of focus or document, and the writes you assert | Unobserved changes, a later asynchronous write or the wrong real chooser | Save two different documents and reopen both files |
| Announcement callback | Recorded order, total, destination and supplied priority | System delivery and speech | VoiceOver in the intended window |

Keep stepper and segmented control activation, pop-up menus, sheets and application routing in visible tests. For asynchronous work, wait for a controlled completion before asserting final counts. Keep the original element for identity and selection checks. A locator can find a replacement with identical text.

The examples use [this checkout](README.md#install-from-github). For [0.5.0](https://github.com/jtlopezdev/appkit-testing-library/blob/0.5.0/Migration.md), [0.4.0](https://github.com/jtlopezdev/appkit-testing-library/blob/0.4.0/Migration.md) or [0.3.0](https://github.com/jtlopezdev/appkit-testing-library/blob/0.3.0/Migration.md), use the matching cookbook.

## Choose a shortcut test

Start with a fresh fixture for each route. Use the least setup that still catches the deliberate break.

| Deliberate break | Test | Evidence to require |
| --- | --- | --- |
| Remove a button's binding | `button.performKeyEquivalent(command: "k")` | One action on the intended record when healthy. A click could still work with a broken shortcut. |
| Consume Command-K in a parent view | `button.performWindowKeyEquivalent(command: "k")` | The correct recipient and action count. A window can return true for either handler. |
| Let another editor consume Command-Left | `host.performWindowKeyEquivalent(commandArrow: .leftArrow)` | Selection, interception count and the next edit. A refused offer leaves the normal editing path untested. |
| Count a shortcut but decline it | `field.performFocusedWindowKeyEquivalent(command: "a")` | Require a true window answer, one interception and the intended next edit. |
| Swallow Command-F in the window | `pane.verifyWindowDeclines(command: "f")` with an unchanged-state check | The original pane keeps focus and no Find field appears. A detached menu can still work when the window consumes the shortcut. |
| Swallow Command-F in the root menu | `prepared.verify(shortcut, in: root, item: find, target: controller)` with an effect closure | One matching menu dispatch and the original Find field gaining focus. Starting in the submenu [missed this defect](Verification/MoonRabbit/README.md#check-the-detached-root). |
| Transfer focus during typing after Escape | `pane.typePrintableASCII("abc")` on the original handle | Check [both shell receipts](Verification/MoonRabbit/README.md#check-the-next-destination). Use a [foreground journey](Verification/README.md#pair-a-search-test-with-a-keyboard-journey) for application routing. |

The [Tags example](Examples/Tags/Tests/TagsTests/TagShortcutTests.swift) exercises the button, plain menu letter, shifted menu letter and menu arrow independently. Spell a shifted menu letter in uppercase on the item. The [Export experiment](Verification/MoonRabbit/README.md#separate-key-matching-from-export) found that a lowercase letter with an explicit Shift mask could take the unshifted shortcut. Keep a foreground case for application precedence, keyboard layout and Return while a deferred field binding is active. An error or a false answer can follow delivery. Never follow a refusal with another offer to complete the action.

## Inspect a panel after native dismissal

In a component test, try two rows with identical visible text and different IDs. Reorder them and compare both selected indices. Use a local callback to record which ID Return actually requested. The [Moon Rabbit picker study](Verification/MoonRabbit/README.md#check-the-next-destination) caught an incorrect destination even with the expected row selected.

Use this sequence in an **application integration test** that already owns the window interaction. Keep the visible steps out of quiet component tests.

1. Open the picker through the app and verify the selected record by identity. Exercise Return or Escape through the app once.
2. Immediately check that the panel is hidden, the controller is closed and the intended window and first responder received focus. When routing matters, verify which editor receives the next input. Avoid calling a dismissal helper, ordering the panel out or restoring focus before these assertions. Any of those actions could repair the defect.
3. Borrow the now-hidden panel. Check both sets of counts and selections from one snapshot. An empty viewport can hide stale rows or an offscreen selection.
4. Close the borrowed host before reopening the picker through the app. Verify the new invocation loads the expected records and accepts input.

<!--
SPDX-SnippetBegin
SPDX-SnippetCopyrightText: 2026 AppKitTesting contributors
SPDX-License-Identifier: MIT-0
-->

```swift
@MainActor
func checkClearedResults(in panel: NSWindow) throws {
    let host = try AppKitHost(window: panel)
    defer { host.close() }
    let table = try host.byRole(.table, name: "Terminal panes").exactlyOne()
    let state = try table.tableSnapshot
    #expect(state.nativeRowCount == 0)
    #expect(state.axRowCount == 0)
    #expect(state.nativeSelectedRowIndexes.isEmpty)
    #expect(state.axSelectedRowIndexes.isEmpty)
    try host.checkIsolation()
}
```

<!-- SPDX-SnippetEnd -->

Run the helper on the main actor. A borrowed host samples isolation and cannot reconstruct a temporary presentation between checks. The [Moon Rabbit results](Verification/MoonRabbit/Followup.md) show why both phases matter. Eight tests detected stale rows, but only one of three selected focus tests caught the wrong responder.

## Choose a size contract

**Imposed frame.** Moon Rabbit’s pane reserves a minimum of 124 × 52 points in a window. Its layout also needs to handle less space. In a detached test, verify the imposed frame before checking the child. Here the terminal should get all 110 available points.

<!--
SPDX-SnippetBegin
SPDX-SnippetCopyrightText: 2026 AppKitTesting contributors
SPDX-License-Identifier: MIT-0
-->

```swift
let terminal = NSView()
let pane = TerminalPaneChrome(terminal: terminal)
let imposed = NSSize(width: 110, height: 150)
pane.setFrameSize(imposed)
pane.layoutSubtreeIfNeeded()
try #require(pane.frame.size == imposed)
#expect(terminal.frame.width == 110)
#expect(pane.bounds.contains(terminal.frame))
```

<!-- SPDX-SnippetEnd -->

**Window constraints.** In a separate fixture, leave the constraints active. Check the initial size and the result of one request. On macOS 27.3, the same pane measured 124 × 150 when mounted at 110 × 150. A request for 260 × 50 yielded 260 × 52. These numbers belong to this fixture. See the [boundary tests](Tests/AppKitTestingTests/ResizeTests.swift) and [Tags example](Examples/Tags/Tests/TagsTests/ConstrainedLayoutTests.swift).

<!--
SPDX-SnippetBegin
SPDX-SnippetCopyrightText: 2026 AppKitTesting contributors
SPDX-License-Identifier: MIT-0
-->

```swift
let pane = TerminalPaneChrome(terminal: NSView())
let host = try AppKitHost(pane, size: NSSize(width: 110, height: 150))
defer { host.close() }
try #require(try host.contentSize == NSSize(width: 124, height: 150))
let actual = try host.requestContentSize(NSSize(width: 260, height: 50))
#expect(actual == NSSize(width: 260, height: 52))
try host.resize(to: NSSize(width: 124, height: 52))
```

<!-- SPDX-SnippetEnd -->

Use `resize(to:)` when the exact result is a precondition. It throws `.rejected` on a mismatch. The content may already have resized. Inspect `host.contentSize` without retrying. Removing constraints or accepting any larger frame would lose the original test.

Measure after window layout. In this fixture, laying out just the pane gave it 124 points while the window’s content rectangle still measured 110. The window caught up on the next main queue turn. The size APIs finish pending view and window layout before reading the root frame, without sending a second request. They cannot account for later application callbacks.

**User resizing.** Keep the running app test that drags the window edge or split divider. Check the eventual pane sizes and which editor receives the next keystroke. A hidden request cannot establish live resize callbacks, screen constraints or cross-window focus.

## Replace a subview walk

Mount the real picker cell with long titles and paths. In an isolated test, use a fresh host per fixture. Make the deliberately compressible path a control for the test itself.

<!--
SPDX-SnippetBegin
SPDX-SnippetCopyrightText: 2026 AppKitTesting contributors
SPDX-License-Identifier: MIT-0
-->

```swift
let host = try AppKitHost(cell, size: NSSize(width: 520, height: 46))
defer { host.close() }
for width in [280, 296, 336] {
    try host.resize(to: NSSize(width: width, height: 46))
    let status = try host.staticText("Result Ready")
    let layout = try status.textLayout
    #expect(layout.fitsWithoutClipping, "\(layout)")
    #expect(layout.intrinsicWidth > 0)
    #expect(layout.availableSize.width >= layout.intrinsicWidth - 1)
    let path = try host.staticText(folder)
    #expect(try !status.overlaps(path))
    let compressed = try path.textLayout
    #expect(compressed.availableSize.width > 0)
    #expect(compressed.availableSize.width < compressed.intrinsicWidth)
}
```

<!-- SPDX-SnippetEnd -->

The one-point allowance comes from [Moon Rabbit’s picker](Verification/MoonRabbit/Hidden.swift). It applies only to its width comparison. Use `availableSize` for comparisons with intrinsic or required sizes. All three are in label points. The frame is in host coordinates and can be larger on a [scaled label](Tests/AppKitTestingTests/ConsumerTests.swift).

Keep the fit and overlap assertions independent. The [drawing study](Verification/README.md#compare-label-fit-with-appkit-drawing) found labels that met their intrinsic width and still drew differently. In the [paired migration study](Verification/README.md#migration-comparison-results), both labels fit and their accessibility frames remained apart even when the view frames overlapped.

A transparent label can fit. Check the native label’s `alphaValue` for opacity and `layout.fitEstimate == .fits` for sizing alone. For a wrapping label, check `requiredHeight`, available height and line limit together. Intrinsic size can depend on wrapping. A nil truncation reading means the control cannot establish whether it drew an ellipsis.

## Replace a direct action

Use `try host.button("Save").press()` once. Assert that the intended record changed exactly once, the UI now shows the saved state and unrelated records are untouched. Never retry a throwing action. It may already have changed the model. See the [tag editor](Examples/Tags/Tests/TagsTests/TagEditorTests.swift) and [validation recovery](Examples/Tags/Tests/TagsTests/ValidationRecoveryTests.swift).

If two rows both expose Save, inspect `AppKitTestError.candidates` locally with synthetic data. Scope the locator to the intended record using `within:`. Keep a locator across reloads and use `read()` for a new snapshot. Keep an element when the same control must survive. An explicit scope also preserves identity. [Scoped editing](Examples/Tags/Tests/TagsTests/ScopedEditTests.swift) exercises both row orders.

## Split a Find journey

**Keep the old result available.** In a fresh fixture, start a search and hold its completion. Use a faster edit, then return to the original query. Deliver the older reply and wait for the producer to retire. Count which requests committed, including any stale write that produced identical text. Repeat across Escape and reopen. Check the field's original editor and the pane's session with `watchFocus(tracking:)` and verify the actual selection.

Use the [Tags permutations](Examples/Tags/Tests/TagsTests/DelayedReplyTests.swift) for an injected lookup. The [Moon Rabbit study](Verification/MoonRabbit/README.md#delay-find-results-and-export-destinations) suspends a completed result in its original task so that cancellation still reaches the worker. With a borrowed window, forward responder changes to `watch.sample()` and keep the production observer in place. Compare the final document separately. A watch can detect loss of context, but the application must decide how to handle the late response.

For a component that accepts a window announcement callback, pass a fresh recorder at construction. This replaces the system posting boundary in the hidden fixture. An app that calls `NSAccessibility.post` directly needs a local adapter at that boundary.

<!--
SPDX-SnippetBegin
SPDX-SnippetCopyrightText: 2026 AppKitTesting contributors
SPDX-License-Identifier: MIT-0
-->

```swift
let recorder = AnnouncementRecorder()
let bar = TerminalFindControls(windowIsKey: { _ in true }, announce: recorder.record)
let host = try AppKitHost(bar, size: NSSize(width: 320, height: 52))
defer { host.close() }
bar.searchText = "café 🐇"
bar.focusSearchField()
let field = try host.searchField("Find in Terminal")
let before = try field.textSelection
try #require(before.text == "café 🐇")
for _ in 0..<2 {
    bar.setFindStatus(.notFound)
    #expect(try host.staticText("No matches").atLookup.value == "No matches")
    #expect(recorder.requestCount == 1)
    #expect(try recorder.messages(in: host) == ["No matches"])
    try #require(try field.isFocused)
    #expect(try field.textSelection == before)
}
try host.typePrintableASCII("oo")
#expect(try host.searchField("Find in Terminal").atLookup.value == "oo")
#expect(bar.searchText == "oo")
```

<!-- SPDX-SnippetEnd -->

Check both assertions. In the [Moon Rabbit comparison](Verification/MoonRabbit/README.md#comparing-two-generations-of-component-tests), redirecting the only request left the total correct. Sending one extra request to another window left this host’s messages correct.

If your callback also supplies an `NSAccessibilityPriorityLevel`, pass `recorder.recordWithPriority` and compare `try recorder.requests(in: host).map(\.priority)` with the expected order. With `recorder.record` each priority is nil. Neither callback measures delivery.

The setup selects a query through the component’s entry point. The replacement goes through the native editor. The key-window condition is simulated, so retain [the real split-window journey](Verification/MoonRabbit/Visible.swift). Verify which terminal receives the next line after dismissal. For delayed callbacks, finish the controlled request or wait for the actual completion signal before checking the final count. A single snapshot cannot exclude later feedback.

Accessible names use case-sensitive Swift String equality, including canonical equivalence. For a regex that must preserve its precise spelling, compare `#expect(bar.searchText.utf8.elementsEqual(originalPattern.utf8))` before replacing the text. Check the actual stored value independently of the accessible name.

To verify a request while the panel is still visible, take `let sent = recorder.snapshot(for: panel)` and check `sent.requests.map(\.message)` and `sent.otherCount == 0`. Repeat the read after any nested update and cleanup. Avoid hiding a window to inspect its requests.

### Catch a reversed Find action

With two matches, Next and Previous both select the other match. Use three. In the [runnable example](Examples/Tags/Tests/TagsTests/FindDirectionTests.swift), a case-sensitive search for `cat` in `🐇 cat Cat cat cat` matches UTF-16 offsets 3, 11 and 15. Start on the last match. Keep the original document handle so a replacement with the same name cannot satisfy the check.

<!--
SPDX-SnippetBegin
SPDX-SnippetCopyrightText: 2026 AppKitTesting contributors
SPDX-License-Identifier: MIT-0
-->

```swift
let document = try host.textArea("Tag list")
let original = try document.textSelection
try #require(original.range == NSRange(location: 15, length: 3) && original.text == "cat")
try host.button("Next").press()
let afterNext = try document.textSelection
#expect(afterNext.range == NSRange(location: 3, length: 3))
#expect(afterNext.text == original.text && afterNext != original)
try host.button("Previous").press()
let afterPrevious = try document.textSelection
#expect(afterPrevious == original)
```

<!-- SPDX-SnippetEnd -->

Swap the two button selectors in a disposable copy. Next now selects offset 11 instead of 3. Previous still returns to 15 and the action count is still two. Checking only the final selection or count misses the defect. Restore the selectors and rerun the same test.

On a wrapped page, also compare the underlying native ranges with independently expected physical rows. A soft line separator can occupy one TextKit unit and zero accessible units. Selection equality uses the accessible range, exact UTF-16 units and `nativeAffinity`. Compare the first two individually if your control has no native editor. [Equal snapshots](Tests/AppKitTestingTests/SelectionAffinityTests.swift) can still respond differently to Shift–Right, so assert the next movement and edit. If an older callback can restore a saved selection, check what observers saw during the edit and again when it returned. The [Moon Rabbit study](Verification/MoonRabbit/README.md#which-selection-survives-a-repaint) includes an intervening change back to the original range.

An in-progress drag can defer the native notification until after a selection read. If you own the editor, [report an installed change](Examples/Tags/Tests/TagsTests/TagSelectionTests.swift) synchronously with `Element.TextSelection.reportChange(in: editor)`. Include secondary ranges and affinity. To require that no writer intervened, report confirmed reinstallations too. Unreported round trips can still escape the read. Keep the visible test for actual pointer tracking.

Keep a visible Shift-Return test if the delegate reads `NSApp.currentEvent`. Start on the middle match and check that the previous match wins. A hidden `try host.pressKey(.return, modifiers: .shift)` delivers Shift directly to the responder and leaves the application’s current event alone.

## Replace a table assertion

[Check each navigation step](Examples/Tags/Tests/TagsTests/TableKeyboardTests.swift). Compare the selected row indexes with the expected record and summary immediately, then filter or reload and compare again. A row number can stay constant while its record changes. Use a controlled data source to test out-of-order replies. Keep a visible test if the behavior depends on scrolling or a system suggestion window.

## Diagnose a failure

Add the optional [AppKitTestingAssertions](Sources/AppKitTestingAssertions/AppKitTestingAssertions.docc/AppKitTestingAssertions.md) product to your Swift Testing target alongside `AppKitTesting`, as in the [Tags manifest](Examples/Tags/Package.swift). Import both modules. If you copied the 0.3.0 helper, remove that copy when you switch. Use a synthetic literal expectation and pass a throwing expression directly to catch query failures.

<!--
SPDX-SnippetBegin
SPDX-SnippetCopyrightText: 2026 AppKitTesting contributors
SPDX-License-Identifier: MIT-0
-->

```swift
let document = try host.textArea("Kept visible text")
let field = try host.searchField("Find in kept text")
try field.focus()
try host.requireUI("Find has focus before typing", try field.isFocused, on: field)
try host.typePrintableASCII("cat")
try host.pressKey(.escape)
host.expectUI("Escape restores document focus", try document.isFocused, on: document)
```

<!-- SPDX-SnippetEnd -->

Here the reader handles Escape by returning focus to the original document. Use `expectUI` to report an unexpected destination and keep checking. Use `try host.requireUI` for a prerequisite and let the error propagate to stop the test. Both helpers report a false condition or thrown observation at the caller and attach the same redacted report.

For a separate layout check, pass the snapshot that you measured.

<!--
SPDX-SnippetBegin
SPDX-SnippetCopyrightText: 2026 AppKitTesting contributors
SPDX-License-Identifier: MIT-0
-->

```swift
let status = try host.staticText("No matches")
let layout = try status.textLayout
host.expectUI("Status to fit", layout.fitsWithoutClipping, on: status, layout: layout)
```

<!-- SPDX-SnippetEnd -->

Each check evaluates its expression once. The optional `layout:` includes the exact snapshot, even when a subsequent layout pass has moved the control. The report distinguishes label points from host coordinates. In ordinary Swift Testing checks use `#expect(layout.fitsWithoutClipping, "\(layout)")` for the same sizing detail.

In the [compressed picker](Verification/MoonRabbit/README.md#checking-the-updated-cookbook) the label had 28 points available and needed about 85. Its frame was entirely inside its ancestors. The failed check pointed to the label's width. It could not tell us whether the user saw an ellipsis.

The issue includes a short tree preview and the attachment contains the full report. The optional `on:` argument puts the captured target’s state or lookup failure near the top. Match its row number to the actual focus in that report. If the lookup itself might fail, use `host.expectUI("Find to retain focus", try host.searchField("Find in Terminal").isFocused)`.

The helper leaves ordinary `#expect` and `#require` unchanged. In XCTest capture `try host.failureReport(for: field)` before teardown. Run `mkdir -p .build/attachments` followed by `swift test --attachments-path .build/attachments` and retain that directory on CI failure. Xcode displays the attachment in the test result.

The report omits values, names, identifiers, arbitrary roles and action arguments. It includes exposed focus, states, frames, clipped rectangles and the last twelve attempted library interactions. A logged attempt does not prove delivery. Application callbacks outside the library are absent. Geometry and roles can still reveal structure. Use synthetic data for the expectation, other assertion output, debug trees and recorder messages.

Run `make diagnostics` here to check seven deliberate failures in a disposable SwiftPM consumer. Use `./Verification/test-diagnostics.sh --xcode` to check the same cases in an Xcode result bundle. Each probe requires the expected failures at the caller and all seven redacted attachments.

### Keep the failure report in GitHub Actions

In a macOS job with Swift Testing and the helper installed, use these two steps. Give each job in a matrix a distinct artifact name. This keeps only files matching the helper’s naming pattern. Reserve that prefix for redacted reports and review artifact access before enabling uploads.

<!--
SPDX-SnippetBegin
SPDX-SnippetCopyrightText: 2026 AppKitTesting contributors
SPDX-License-Identifier: MIT-0
-->

```yaml
- name: Run component tests
  run: |
    mkdir -p "$RUNNER_TEMP/appkit-reports"
    swift test --attachments-path "$RUNNER_TEMP/appkit-reports"
- name: Keep AppKit failure reports
  if: failure()
  uses: actions/upload-artifact@cf430e030ddbb5b0abf93d22962f4752f3646cd9 # v7.0.2
  with:
    name: appkit-reports-${{ github.run_attempt }}
    path: ${{ runner.temp }}/appkit-reports/AppKit*.txt
    if-no-files-found: ignore
    retention-days: 7
```

<!-- SPDX-SnippetEnd -->

The test step must fail for a false or throwing check. Keep your existing test completion checks too. A test process that stops early can exit successfully without reaching the assertion.

## Decide whether to retire the old test

Compare healthy, single-defect and restored runs with the same selected methods. Verify the mutation took effect, for example by redirecting to a guaranteed distinct window and observing the wrong destination. A fallback to the correct panel proves nothing. Report distinct defects separately from the methods that detected each one. Record unexercised mutations and incomplete runs separately as inconclusive. Require completed assertions in both. Count visible failures that the component test missed, including any more specific assertion in the original test. Retire only the redundant portion. Keep visible coverage for unsupported routes and pixels even if the component assertions all pass. The [evidence index](Releases/README.md) separates measured cases from migration advice.
