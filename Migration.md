<!--
SPDX-FileCopyrightText: 2026 AppKitTesting contributors
SPDX-License-Identifier: MPL-2.0
-->

# Migrating AppKit tests

These examples use [AppKit Testing Library 0.3.0](README.md#install-from-github). Start with one observable outcome. Write down the starting state, user action, intermediate state and final model change. Keep the original test until both tests pass on healthy code and fail on the same intentional defect. Run one mutation at a time in a disposable copy. Treat a crash, skipped assertion, lost editor or incomplete run as inconclusive.

| Existing assertion | Component check and regression it catches | Visible test to keep |
| --- | --- | --- |
| Walk subviews to find a label | Query the exact accessible name. Check fit at each width to catch compression. | Pixels, z-order, appearance and actual ellipses |
| Invoke a Save selector | Press the named button once. Check validation, model and action count for a disconnected or duplicate action. | Real click, drag, menu or key equivalent |
| Read the field editor directly | Assert the selected UTF-16 range and the next edit to catch a collapsed selection. | ⌘F, Escape and typing in the correct pane |
| Count status labels | Record every announcement request to catch duplicates with the same final label. | Actual VoiceOver delivery, order and pronunciation |
| Set a selected row directly | Send a key and verify AX selection, native indexes and record identity after filtering. | Scrolling, pointer selection and app command routing |
| Compare a badge image by name | Read the image role again after the model update to catch stale state. | Icon pixels, tint and installation in the real tab strip |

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
    #expect(layout.isFullyVisible)
    #expect(layout.intrinsicWidth > 0)
    #expect(layout.frame.width >= layout.intrinsicWidth - 1)
    let path = try host.staticText(folder)
    #expect(try !status.overlaps(path))
    let compressed = try path.textLayout
    #expect(compressed.frame.width > 0)
    #expect(compressed.frame.width < compressed.intrinsicWidth)
}
```

<!-- SPDX-SnippetEnd -->

The one-point allowance comes from [Moon Rabbit’s picker](Verification/MoonRabbit/Hidden.swift). It applies only to its width comparison. Keep the fit assertion independent. The [drawing study](Verification/README.md#compare-label-fit-with-appkit-drawing) found labels that met their intrinsic width and still drew differently. For a wrapping label check `requiredHeight`, height and line limit together. Intrinsic size can depend on wrapping. Compare host points with label points only for unscaled, unrotated views. A nil truncation reading means the control cannot establish whether it drew an ellipsis.

## Replace a direct action

Use `try host.button("Save").press()` once. Assert that the intended record changed exactly once, the UI now shows the saved state and unrelated records are untouched. Never retry a throwing action. It may already have changed the model. See the [tag editor](Examples/Tags/Tests/TagsTests/TagEditorTests.swift) and [validation recovery](Examples/Tags/Tests/TagsTests/ValidationRecoveryTests.swift).

If two rows both expose Save, inspect `AppKitTestError.candidates` locally with synthetic data. Scope the locator to the intended record using `within:`. Keep a locator across reloads and use `read()` for a new snapshot. Keep an element when the same control must survive. An explicit scope also preserves identity. [Scoped editing](Examples/Tags/Tests/TagsTests/ScopedEditTests.swift) exercises both row orders.

## Split a Find journey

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
    #expect(try recorder.messages(in: host) == ["No matches"])
    try #require(try field.isFocused)
    #expect(try field.textSelection == before)
}
try host.typePrintableASCII("oo")
#expect(try host.searchField("Find in Terminal").atLookup.value == "oo")
#expect(bar.searchText == "oo")
```

<!-- SPDX-SnippetEnd -->

The setup selects a query through the component’s entry point. The replacement goes through the native editor. The key-window condition is simulated, so retain [the real split-window journey](Verification/MoonRabbit/Visible.swift). Verify which terminal receives the next line after dismissal. For delayed callbacks, finish the controlled request or wait for the actual completion signal before checking the final count. A single snapshot cannot exclude later feedback.

## Replace a table assertion

[Check each navigation step](Examples/Tags/Tests/TagsTests/TableKeyboardTests.swift). Compare the selected row indexes with the expected record and summary immediately, then filter or reload and compare again. A row number can stay constant while its record changes. Use a controlled data source to test out-of-order replies. Keep a visible test if the behavior depends on scrolling or a system suggestion window.

## Diagnose a failure

Copy [ExpectUI.swift](Examples/Tags/Tests/TagsTests/ExpectUI.swift) into your Swift Testing target. Use a literal expectation and pass the throwing expression directly so the helper can catch a failed query.

<!--
SPDX-SnippetBegin
SPDX-SnippetCopyrightText: 2026 AppKitTesting contributors
SPDX-License-Identifier: MIT-0
-->

```swift
host.expectUI("Find to retain focus after feedback", try field.isFocused, on: field)
```

<!-- SPDX-SnippetEnd -->

This evaluates the expression once. A failed check records a nonfatal issue at the caller with a short tree preview and attaches the full report. The optional `on:` argument puts the captured target’s state or lookup failure near the top. Match its row number to the actual focus in that report. If the lookup itself might fail, use `host.expectUI("Find to retain focus", try host.searchField("Find in Terminal").isFocused)`.

The helper leaves ordinary `#expect` and `#require` unchanged. For a precondition that must stop the test, use `#require`. In XCTest capture `try host.failureReport(for: field)` before teardown. Run `mkdir -p .build/attachments` followed by `swift test --attachments-path .build/attachments` and retain that directory on CI failure. Xcode displays the attachment in the test result.

The report omits values, names, identifiers, arbitrary roles and action arguments. It includes exposed focus, states, frames, clipped rectangles and the last twelve attempted library interactions. A logged attempt does not prove delivery. Application callbacks outside the library are absent. Geometry and roles can still reveal structure. Use synthetic data for the expectation, other assertion output, debug trees and recorder messages.

Run `make diagnostics` here to check two deliberate failures in a disposable SwiftPM consumer. Use `./Verification/test-diagnostics.sh --xcode` to check the same cases in an Xcode result bundle. Each probe requires the expected failures at the caller and both redacted attachments.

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

Compare a healthy run and a one-defect run for each claim. Require completed assertions in both. Count visible failures that the component test missed, including any more specific assertion in the original test. Retire only the redundant portion. Keep visible coverage for unsupported routes and pixels even if the component assertions all pass. The [evidence index](Releases/README.md) separates measured cases from migration advice.
