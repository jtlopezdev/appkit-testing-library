<!--
SPDX-FileCopyrightText: 2026 AppKitTesting contributors
SPDX-License-Identifier: MPL-2.0
-->

# AppKit Testing Library

Use **AppKit Testing Library** with Swift Testing or XCTest to test a view or view controller in isolation. Mount it in a hidden window, find controls by accessible role and name, interact with real AppKit controls and check what changed. You can keep using your Mac while the tests run. The library never launches your app, posts desktop events or asks for Accessibility permission.

Use **XCUITest** for end-to-end journeys through the running app. For example, test validation, focus and the submitted value of a tag editor here. In a visible test, open the editor from the app menu, save a tag, reopen the document and check the result. One journey can complement many component tests.

This Swift package is experimental. It needs a Mac windowing session, Swift 6.2+ and macOS 15+. It has no third-party dependencies. Use it with Swift Testing or XCTest.

[Six comparisons at the 0.3.0 tag](Releases/README.md#foreground-runs-at-the-030-tag) and [twelve earlier comparisons](Verification/README.md#scope-of-the-evidence) covered macOS 15, 26 and 27. In every completed run, both drivers matched the same 5,165 ordered observations and caught all 121 deliberately introduced defects. Stepper hit testing and system accessibility findings varied by OS. Strict cross-version verification remains open.

**[Which tests can I retire?](Migration.md#choose-what-to-migrate)** In [Moon Rabbit](Releases/Development-0.3.0.md), hidden tests caught all five component defects. XCUITest alone caught a broken ⌘F shortcut and focus returning to the wrong terminal. See the [per-workflow results](Verification/README.md#defects-caught-by-workflow) and [release evidence](Releases/README.md).

This checkout adds [delayed reply and focus checks](#answer-requests-out-of-order), [window and detached root shortcut checks](Migration.md#choose-a-shortcut-test) and [small offscreen drawing samples](#check-what-a-badge-draws). [Search the versioned API reference](https://jtlopezdev.github.io/appkit-testing-library/) or [build it locally](#search-the-api-reference).

## A first test

[This test](Examples/Tags/Tests/TagsTests/CheckboxTests.swift) uses a stock checkbox. [Install with Swift Package Manager](#install-from-github) to try it. All README code examples are [free to copy without attribution](#license).

<!--
SPDX-SnippetBegin
SPDX-SnippetCopyrightText: 2026 AppKitTesting contributors
SPDX-License-Identifier: MIT-0
-->

```swift
import AppKit
import AppKitTesting
import Testing

@Test @MainActor
func togglingPinChangesItsAccessibleState() throws {
    let box = NSButton(checkboxWithTitle: "Pin", target: nil, action: nil)
    box.sizeToFit()
    let host = try AppKitHost(box, size: box.frame.size)
    defer { host.close() }

    let pin = host.byRole(.checkBox, name: "Pin")
    let before = try pin.exactlyOne()
    try #require(before.atLookup.checkState == .off)
    try before.press(requiringCenterHit: true)
    let after = try pin.read()
    #expect(after.checkState == .on)
}
```

<!-- SPDX-SnippetEnd -->

A checkbox stretched to fill the host can have a center outside its clickable area. This example fits the host to the checkbox. `requiringCenterHit` checks the midpoint. For an `NSButton`, it also checks the center of the accessibility frame, activation points and nearby positions where a click can land. It can refuse a working click. A successful press calls `performClick` and sends no mouse event.

Build a reusable `Locator` with `host.byRole`. Use `exactlyOne()` when you need to act on a specific control. Its `Element` handle keeps the original identity and the values captured in `atLookup`. A replacement button cannot inherit a pending press.

### Choose a check by task

| Task | Recipe and API | What a passing check can miss |
| --- | --- | --- |
| Remove the last control | [Wait for removal](#check-that-the-right-thing-disappeared) with [`waitForRemoval`](Sources/AppKitTesting/Locator.swift) | A matching control reappears between samples |
| Dismiss a picker | [Borrow the hidden panel](Migration.md#inspect-a-panel-after-native-dismissal) and read [`tableSnapshot`](Sources/AppKitTesting/Tables.swift) | [Focus returns to the wrong editor](Verification/MoonRabbit/Followup.md) |
| Check a label | [Measure the layout](#check-whether-a-label-fits) with [`fitsWithoutClipping`](Sources/AppKitTesting/LabelFit.swift) | [A transparent label still fits](Tests/AppKitTestingTests/ObservationContractTests.swift) |
| Verify an announcement | [Check the destination](#short-queries-and-failure-reports) with [`snapshot(for:)`](Sources/AppKitTesting/AnnouncementRecorder.swift) | VoiceOver never speaks the message |

See the [migration matrix](Migration.md#choose-what-to-migrate) for more tasks. The [Moon Rabbit comparison](Verification/MoonRabbit/Followup.md) lists which tests detected each defect.

### Choose which control to observe

| Expression | Question |
| --- | --- |
| `element.atLookup.isFocused` | Was this control focused when I found it? |
| `try element.isFocused` | Is that same control focused now? |
| `try locator.read().isFocused` | Is the unique current match focused, even if it replaced the original? |

Use `read()` for a fresh `Element.Observation`. This immutable, equatable value can outlive the host and cross actor boundaries. If preserving a user's editing session matters, keep the original element and check its selection after the update. A replacement field with the same text can pass a fresh query.

On an `Element`, use methods such as `focus()` to request actions. The throwing properties `isFocused`, `textSelection`, `geometry`, [`textFits` and `textLayout`](#check-whether-a-label-fits), `hasTruncatedGlyphs`, `tableSnapshot` and `customActionNames` each inspect the original control again. Bind a reading once when checking related values, for example `let selection = try field.textSelection`, then compare `selection.range` and `selection.text`.

An accessibility getter can change another control. If a view is hidden or moves between parents during a query, the library can throw `.stale`. Let the update finish and query again. If an interaction throws, check which effects already happened before deciding what to do. Never retry an action automatically.

## Use it in a project

The examples use this checkout. For a pinned dependency, see the [0.8.0 guide](https://github.com/jtlopezdev/appkit-testing-library/blob/0.8.0/README.md) or the guide at your tag.

Give the test target access to your AppKit view or controller. Choose one of the following dependency configurations.

### Install from GitHub

Add the following dependency in `Package.swift` to accept patch updates in the 0.8 series. In Xcode, use **Up to Next Minor Version** starting at **0.8.0**. For element-bound typing, window offers, the `in: root` menu overload, prepared Command-arrows, `sampleDrawing` and layer invalidation, [use this checkout](#use-a-checkout-next-to-your-package).

<!--
SPDX-SnippetBegin
SPDX-SnippetCopyrightText: 2026 AppKitTesting contributors
SPDX-License-Identifier: MIT-0
-->

```swift
.package(url: "https://github.com/jtlopezdev/appkit-testing-library.git",
         .upToNextMinor(from: "0.8.0"))
```

<!-- SPDX-SnippetEnd -->

Link the product in the test target’s `dependencies`. SwiftPM uses the repository name as the package identity for this URL.

<!--
SPDX-SnippetBegin
SPDX-SnippetCopyrightText: 2026 AppKitTesting contributors
SPDX-License-Identifier: MIT-0
-->

```swift
.product(name: "AppKitTesting", package: "appkit-testing-library")
```

<!-- SPDX-SnippetEnd -->

For [Swift Testing attachments](Migration.md#diagnose-a-failure), also add `.product(name: "AppKitTestingAssertions", package: "appkit-testing-library")` to the test target and import both modules. XCTest users only need `AppKitTesting`.

### API compatibility

The public Swift API and documented interaction guarantees are experimental until 1.0.

- **Patch releases** such as 0.1.1 preserve source compatibility, minimum Swift and macOS versions, and documented behavior. A bug fix can expose a test that previously passed incorrectly.
- **Minor releases** such as 0.2.0 may change names, signatures, interaction semantics or platform requirements. Read the [release notes](https://github.com/jtlopezdev/appkit-testing-library/releases) for breaking changes and migration steps before updating the dependency range.

Assert on typed errors such as `AppKitTestError.reason`. Diagnostic wording, debug trees and serialized snapshots can change between patches. [Platform differences](Verification/README.md#scope-of-the-evidence) can also affect results with the same library version.

### Use a checkout next to your package

With `appkit-testing-library` next to your Swift package, use the two entries below together. The [consumer manifest](Examples/Tags/Package.swift) uses the same alias with a path relative to the example.

<!--
SPDX-SnippetBegin
SPDX-SnippetCopyrightText: 2026 AppKitTesting contributors
SPDX-License-Identifier: MIT-0
-->

```swift
.package(name: "AppKitTestingLibrary", path: "../appkit-testing-library")
```

<!-- SPDX-SnippetEnd -->

<!--
SPDX-SnippetBegin
SPDX-SnippetCopyrightText: 2026 AppKitTesting contributors
SPDX-License-Identifier: MIT-0
-->

```swift
.product(name: "AppKitTesting", package: "AppKitTestingLibrary")
```

<!-- SPDX-SnippetEnd -->

Here is a [controller test](Examples/Tags/Tests/TagsTests/TagEditorTests.swift) for the example package's [tag editor](Examples/Tags/Sources/Tags/TagEditor.swift). Run `make examples` to exercise both snippets and the [XCTest example](Examples/Tags/Tests/TagsTests/TagEditorXCTests.swift).

<!--
SPDX-SnippetBegin
SPDX-SnippetCopyrightText: 2026 AppKitTesting contributors
SPDX-License-Identifier: MIT-0
-->

```swift
import AppKitTesting
import Tags
import Testing

@Test @MainActor
func addingATagUpdatesTheConfirmation() throws {
    let host = try AppKitHost(TagEditor())
    defer { host.close() }

    let tag = host.byRole(.textField, name: "Tag")
    try tag.exactlyOne().focus()
    try host.typePrintableASCII("swift")
    try host.byRole(.button, name: "Add tag").exactlyOne().press(requiringCenterHit: true)

    let confirmation = try host.byRole(.staticText, name: "Added swift").read()
    #expect(confirmation.value == "Added swift")
    let remainingText = try tag.read().value
    #expect(remainingText == "")
}
```

<!-- SPDX-SnippetEnd -->

The [validation test](Examples/Tags/Tests/TagsTests/ValidationRecoveryTests.swift) submits an empty tag and starts typing without moving focus. It checks both the button and Return. Keep a visible test for window-level input routing.

### Run one component test

From this checkout, run `swift test --package-path Examples/Tags --filter addingATagUpdatesTheConfirmation`. For XCTest use `swift test --package-path Examples/Tags --filter testEmptyTagShowsAnError`. In your project, run the test in your usual test target or Xcode’s test navigator.

To see which assertion matters, omit `field.stringValue = ""` from [`addTag()`](Examples/Tags/Sources/Tags/TagEditor.swift) in a disposable copy. The confirmation still reads “Added swift”. The second assertion catches the uncleared field and shows the text left behind. Restore the line and run the same test again.

You can run your component tests without writing a matching visible test for each one.

### Set up and close the host

Mount one detached view or controller per test on the main actor. The initial `size:` (default 640 × 480 points) is a request. AppKit can adjust it during layout. [Choose the contract first](Migration.md#choose-a-size-contract).

| What you need to test | How to exercise it |
| --- | --- |
| An imposed frame, including a size below the minimum | Keep a detached view test. Call `setFrameSize`, run layout and assert the actual frame before checking children. |
| A component in a hidden window | Check `try host.contentSize` after mounting. Use `try host.resize(to: size)` for an exact result or assert the size returned by `try host.requestContentSize(size)` to test negotiation. |
| How a window responds to the user | Retain a visible test for edge drags, live resizing, screen limits and focus restoration. |

The size APIs finish pending view and window layout and measure the hosted root frame. An exact resize throws `.rejected` if AppKit chose another size. That size can already be in effect. Read it without repeating the request. Verify the original field's focus, selection and next edit if they must survive a resize.

For an existing hidden window, use `try AppKitHost(window: window)` and retain its controller. Resizing changes that window. Closing the host leaves a borrowed window open. Isolation failures identify ownership and the visible, key and main flags. An owned window remembers a blocked presentation attempt. A borrowed window only reports its current state. [Check native dismissal first](Migration.md#inspect-a-panel-after-native-dismissal).

Create a borrowed window with `defer: false` for keyboard or mouse input. A deferred window can have no window number. A text view accepted a whole string even though none of the key events identified the correct window. The host now refuses those keys. A button cell’s tracking test also needs an event that identifies the hosted window. Without one, geometry reports a missed center and a checked press fails. A host that creates its own window handles this setup for you. For an existing nib, see the [test-only window setting](Verification/Independent/README.md) we used to keep the same controller and connections.

**Commit before cleanup.** If leaving a field should save an edit, send Tab or move focus and verify the result. On [teardown](Tests/AppKitTestingTests/EditorTeardownTests.swift) an owned host suspends the actions of the active field and its cell while cancelling the pending edit and detaching the fixture. It restores them on the same cell unless the fixture installed another action. Earlier callbacks and continuous binding updates can persist. A custom field that refuses cancellation may still update a binding or notify its delegate during detachment. Borrowed windows keep their editing session.

**For large suites.** Close each host as soon as its test finishes. With several hosts open across a pause, focusing a combo box can leave closed windows alive on macOS 27.2.1. Run these tests separately or use `swift test --no-parallel` and avoid overlapping hosts within the same test.

**Your callbacks still run.** Keep application launch, real I/O and presentation behind controlled collaborators. The host blocks presentation of its own window and checks for loss of isolation. Configured control actions need an explicit target. The library rejects `NSApplication` and known targets in other windows. The host [checks for changes to the action or target](Tests/AppKitTestingTests/ActionRouteTests.swift) during native press, shortcut, keyboard and slider validation. A focus transfer can commit the previous field. Pending end-edit actions get the same checks. It cannot prevent arbitrary app code from opening a window, changing the clipboard or sending its own events.

If a control [forwards an action](Tests/AppKitTestingTests/ForwardedActionTests.swift) to another button, switch or slider, keep the entire route local. A control and its [action cell](Tests/AppKitTestingTests/ControlCellTests.swift) must agree on the action and its target. The host refuses known AppKit window presentation, menu and text pasteboard actions along the route. Verify the last control and the resulting application state. A checkbox can toggle even when the button receiving its action is disabled and does nothing.

For [virtual controls](Tests/AppKitTestingTests/VirtualRouteTests.swift), connect the outer group to a native parent in the hosted content. The host checks reported windows along the parent chain, including the accessibility parent of a native cell. A child list alone can expose a nested control for inspection without making it safe to activate. A retained element becomes stale if a different native view takes ownership. When an `NSAccessibilityElement` is itself the target of a control action, give it a local native parent or an explicit hosted window.

## Find controls and wait for changes

Use `name:` for the accessible name, `subrole:` for variants such as `.searchField`, `identifier:` to disambiguate, and `within:` for descendants of an existing element. The filters are cumulative, exact and case-sensitive. Names use Swift `String` equality, so precomposed `é` matches `e\u{301}`. For a regex whose original spelling matters, also check `#expect(actual.utf8.elementsEqual(expected.utf8))` on the stored string. Identifiers, placeholders and editable text never supply a missing name.

A control can report different text or state from its cell. Check the user's result as well as `value` or `checkState`. For example, after turning email off, check that the preference was written. A missing value stays `nil` even when a foreground query reports an empty string.

For a [field with a linked caption](Tests/AppKitTestingTests/NameTests.swift), keep the caption in the same hosted content. A hidden, detached or foreign native caption cannot supply the name. A caption elsewhere in the same content can label a mounted table cell. If a callback moves or replaces the caption during lookup, the query can throw `.stale`.

Start with `let save = host.byRole(.button, name: "Save")`. Choose how many matches your test requires.

| Lookup | No match in a readable scope | One match | Multiple matches |
| --- | --- | --- | --- |
| `save.exactlyOne()` | Throws | Element | Throws |
| `save.atMostOne()` | `nil` | Element | Throws |
| `save.oneOrMore()` | Throws | Array | Array |
| `save.all()` | Empty array | Array | Array |
| `save.read()` | Throws | Element.Observation | Throws |
| `save.wait()` | Waits to deadline | Element | Throws immediately |

All lookups can throw. Avoid `try?` for absence checks because it hides duplicate matches and unreadable scopes. A hidden host root cannot prove absence or completeness. Choose the claim the assertion needs to establish.

| Final tree in the hidden window | `atMostOne()` | `wait(forCount: 0)` | `requireAbsence(for: .zero)` | `waitForRemoval` after one initial match |
| --- | --- | --- | --- | --- |
| Unhidden root with no exposed nodes | `nil` | `[]` | `.unsupported` | Pass |
| Exposed group with no children | `nil` | `[]` | Pass | Pass |
| Hidden root | `.unsupported` | `.unsupported` | `.unsupported` | `.unsupported` |
| Opaque children in the searched scope | `.unsupported` | `.unsupported` | `.unsupported` | `.unsupported` |

The [matrix](Tests/AppKitTestingTests/AbsenceTests.swift) assumes no remaining match and a valid scope. Use `waitForRemoval` for the last control. It establishes initial presence. A zero count only needs one empty result. Sampled absence requires an exposed node at **every** read so that losing the entire interface cannot pass a check intended to watch a live component. Zero duration changes the number of reads, keeping this safeguard. Use an explicit group when the identity of the surviving container matters. Losing that scope throws `.stale`.

Use `try await save.wait()` to act on one control. It rejects duplicates immediately and checks uniqueness again before acting. Use `let rows = try await edits.wait(forCount: 2)` to inspect a collection. It waits through other counts and returns immutable observations. Even `wait(forCount: 1)` checks a count and returns observations. It cannot supply a button to press.

For repeated groups, identify the row by a direct child. A deeply nested label can belong to a different row of the same outer group. [See the counterexample](Tests/AppKitTestingTests/LocatorTests.swift).

Return a `Locator` from a helper so you can reuse it for different records. Resolve it just before the action. The [scoped edit test](Examples/Tags/Tests/TagsTests/ScopedEditTests.swift) checks that only the requested row changes for both Ada and Grace in either order.

<!--
SPDX-SnippetBegin
SPDX-SnippetCopyrightText: 2026 AppKitTesting contributors
SPDX-License-Identifier: MIT-0
-->

```swift
@MainActor
private func recordRow(named name: String, in host: AppKitHost) -> Locator {
    host.byRole(.group).withChild(.staticText, name: name)
}

@MainActor
private func editRecord(named name: String, in host: AppKitHost) async throws {
    let record = recordRow(named: name, in: host)
    let row = try record.exactlyOne()
    let edit = host.byRole(.button, name: "Edit", within: row)
    try await edit.wait(until: \.isEnabled).press()
    _ = try await record.withChild(.staticText, name: "Editing \(name)").wait()
}
```

<!-- SPDX-SnippetEnd -->

In `try await editRecord(named: "Ada", in: host)`, `within: row` keeps the original row’s identity. If the list replaces it while you wait, the operation throws `.stale`. After an intentional reload, resolve `record` again. If Edit times out, the error includes the row filter `with child AXStaticText named "Ada"`.

- `withDescendant` matches at any depth. Multiple conditions can match separate branches. Scopes and structural filters refuse a cycle or two parents claiming the same child. If a reload leaves a [shared Edit button](Tests/AppKitTestingTests/TraversalBoundaryTests.swift) in two rows, traversal order cannot tell you which record it controls.
- In the [search example](Examples/Tags/Tests/TagsTests/SearchSubmissionTests.swift), `let input = try await field.wait { $0.isEligibleForEditing && $0.value == "" }` waits for both conditions on one observation. The predicate receives a read-only value. Keep it free of side effects. The returned handle contains the satisfying observation in `input.atLookup`, without another lookup. Absence and a false result retry. Predicate errors propagate immediately.
- A lookup can [span a state change](Tests/AppKitTestingTests/QuerySequenceTests.swift). A field may disable itself while reporting its value. An action on the returned handle still checks current identity and eligibility.
- Use `wait(until: \.isEligibleForEditing)` before requesting focus. Eligibility does not imply focus. After `try input.focus()`, use `try #require(try input.isFocused)` when typing must reach that field. With [AppKitTestingAssertions](Sources/AppKitTestingAssertions/AppKitTestingAssertions.docc/AppKitTestingAssertions.md), use `try host.requireUI("Find has focus", try input.isFocused, on: input)` to include a redacted report if the prerequisite fails. A disabled field can have `isEditable == true` and still fail this check. An editable text view can pass despite reporting disabled.
- [Wait for presence](Tests/AppKitTestingTests/LocatorWaitingTests.swift) with `try await save.wait()`. For a condition, use the same properties you would assert after a read, such as `try await pin.wait { $0.checkState == .on }`. The default timeout is one second. Ambiguity, stale scopes and cancellation end the wait immediately.
- Use `host.waitUntil` for a condition outside a single control, such as an undo group closing. Predicate errors end the wait.

### Answer requests out of order

A search field can keep focus while you switch documents. A late reply can write to the wrong document even if the final text is correct. In the [Tags example](Examples/Tags/Tests/TagsTests/DelayedReplyTests.swift), inject a queue into the editor’s lookup callback. Pressing Next document repeats the same query.

<!--
SPDX-SnippetBegin
SPDX-SnippetCopyrightText: 2026 AppKitTesting contributors
SPDX-License-Identifier: MIT-0
-->

```swift
let replies = try ReplyQueue<String, String>(in: host)
editor.lookup = replies.capture
let tag = try host.byRole(.textField, name: "Tag").exactlyOne()
try tag.focus()
let first = editor.document
let original = try tag.watchFocus { editor.document }
try tag.typePrintableASCII("a")
try host.button("Next document").press()
#expect(try tag.isFocused)
#expect(first !== editor.document)
let error = #expect(throws: AppKitTestError.self) { try original.verify() }
#expect(error?.reason == .stale)
let current = try tag.watchFocus { editor.document }
#expect(replies.requests == ["a", "a"])
try replies.respond(to: 1, with: "AppKit")
let accepted = try current.read { editor.document.writes }
#expect(accepted == ["AppKit"])
try replies.respond(to: 0, with: "Archive")
let displayed = try current.read { try host.staticText("AppKit").atLookup.value }
#expect(replies.deliveryOrder == [1, 0])
#expect(first.writes.isEmpty)
#expect(editor.document.writes == ["AppKit"])
#expect(displayed == "AppKit")
```

<!-- SPDX-SnippetEnd -->

Each capture gets a zero-based index. Pass a value snapshot for the request. The first attempt consumes that index, even when validation fails. The queue deliberately delivers late replies to exercise the component’s own checks. `deliveryOrder` records callback entry. For work that continues asynchronously, use `host.waitUntil` with a producer completion count before checking the effect. Closing the host or an observed window drops pending replies. Keep callbacks local and provide separate cleanup for any suspended tasks.

When callback 0 triggers an edit that delivers callback 1 synchronously, `replies.activeIndices` reads `[0, 1]` inside the second callback. After both return, `deliveryOrder` reads `[0, 1]` and `returnOrder` reads `[1, 0]`. The [Tags example](Examples/Tags/Tests/TagsTests/DelayedReplyTests.swift) checks that only the newer suggestion was written. A callback return is recorded before the final isolation check. It does not guarantee success or completion of a task started by the callback.

`watchFocus()` checks the original responder and field editor client. Pass an optional closure to track a document by object identity. A watch remembers observed changes after the original returns. For a borrowed window, call `watch.sample()` in its responder change callback. Also sample when the fixture changes documents. A change and return between samples can escape detection. The [Moon Rabbit study](Verification/MoonRabbit/README.md#transfer-the-find-editor-during-validation) exercises both shared and separate editors. Its [reply checks](Verification/MoonRabbit/README.md#challenge-the-reply-checker) distinguish a callback from a selection change and compare the complete files after both reply orders.

The [Moon Rabbit reentry test](Verification/MoonRabbit/README.md#start-a-search-inside-another-result) holds a second search while the first one returns. It checks that two queued Return presses survive, then releases the replacement and checks the exact third match. It also catches a rejected search that left the terminal on the wrong page.

Use `watch.read` for one synchronous observation that can itself trigger a callback. It verifies the watch before and after the read. If verification fails, the caller gets an error. The [publication study](Verification/MoonRabbit/README.md#when-can-a-reader-see-history) records both the raw accessibility answer and the watch's decision.

Even an identical query can start a new request in the same document. If the fixture exposes a distinct object for each request, a second watch can track that object around the same read. Check the model revision separately. [Moon Rabbit's wrapped-line tests](Verification/MoonRabbit/README.md#can-a-reader-see-a-page-that-never-existed) also show why a correct final value can hide an earlier accessibility error.

### Check that the right thing disappeared

To verify a transition, put the action inside `waitForRemoval`. It requires exactly one match, calls the closure once and then checks for zero matches. This works even when the action removes the row before returning. A replacement that matches the same locator still counts as present. The timeout applies after the closure returns.

The [Tags removal test](Examples/Tags/Tests/TagsTests/RemovalTests.swift) also checks the surviving row and the model. Those assertions would catch an implementation that cleared every tag.

<!--
SPDX-SnippetBegin
SPDX-SnippetCopyrightText: 2026 AppKitTesting contributors
SPDX-License-Identifier: MIT-0
-->

```swift
let swift = host.byRole(.group, name: "Swift")
try await swift.waitForRemoval { row in
    try host.byRole(.button, name: "Remove", within: row).exactlyOne().press()
}
_ = try host.byRole(.group, name: "AppKit").exactlyOne()
#expect(list.tags == ["AppKit"])
```

<!-- SPDX-SnippetEnd -->

- Use `try await warning.wait(forCount: 0)` when absence on the first read is acceptable. It cannot establish that the warning ever appeared.
- `try await host.byRole(.button, name: "Retry").requireAbsence(for: .milliseconds(250))` checks immediately, about every 10 ms and once at or after the deadline. A single match or duplicates throw `.unexpectedMatch` with candidates. Zero duration reads once. [Sampled absence](Tests/AppKitTestingTests/AbsenceTests.swift) can miss a transient between reads or observe an update after a late wake-up. Control the producer or record every event when even a brief appearance matters. A readable group with zero children is valid. A cycle or conflicting parents prevent a reliable absence claim. Narrow opaque containers with `within:`. The [settings test](Tests/VerificationTests/HiddenSettings.swift) also waits for validation to finish and checks the warning again.
- Search and combo box accessories, tab items and some table children can be opaque to public in-process APIs. Counts cover readable nodes. A query cannot report absence across known omitted children. Narrow the scope or inspect the table separately. Use `host.requireCompleteTree()` before asserting completeness.

If a long pause between reads would invalidate the result, set a sample budget as in the [tag example](Examples/Tags/Tests/TagsTests/ResponsivenessTests.swift). `try await warning.requireAbsence(for: .seconds(1), maximumSampleGap: .milliseconds(50))` rejects an otherwise clear run when the time from one read's start through the next read's end exceeds 50 ms. A single slow read also counts. A timing overrun throws `.unresponsive` at the end. A match still throws `.unexpectedMatch` immediately. A shorter warning can still escape both reads. Choose a budget that works on your test machine.

## Check whether a label fits

A label’s frame can stay unchanged while its text truncates at every tested width. An inline `#expect(try result.textLayout.fitsWithoutClipping)` can report only `false`. Bind one [layout snapshot](Examples/Tags/Tests/TagsTests/SearchSubmissionTests.swift) at each supported width and include it in the failure message. If you’re still on 0.2.0, check `try result.textFits` and compare `visibleRect` with `frame` from a single `try result.geometry` reading.

<!--
SPDX-SnippetBegin
SPDX-SnippetCopyrightText: 2026 AppKitTesting contributors
SPDX-License-Identifier: MIT-0
-->

```swift
let result = try host.staticText("Found red")
let layout = try result.textLayout
#expect(layout.fitsWithoutClipping, "\(layout)")
```

<!-- SPDX-SnippetEnd -->

The [fit check](Tests/AppKitTestingTests/LabelFitTests.swift) uses AppKit’s native sizing for a readable, static `NSTextField` with a standard cell. It accounts for wrapping, the height of the label and its line limit. It throws for unsupported controls. Tightening can make the estimate conservative. If a callback changes the border or preferred wrapping width during inspection, a detected change throws `.stale`. Finish the update before checking the new layout.

- `fitEstimate` reports `.fits`, `.exceedsLineLimit` or `.exceedsAvailableSpace`. The line limit is checked first. Unsupported or unstable reads throw. Compare intrinsic and required sizes with `availableSize` in label points. The frame is in host points. The snapshot description includes these sizes and clipping without the label text.
- `intrinsicContentSize` and `intrinsicWidth` come from the live field. Wrapping preferences can affect both. A width of `NSView.noIntrinsicMetric` means the field has no intrinsic width. `requiredSize` measures the cell without the field’s line limit, using its current width for wrapping text. Compare `requiredHeight` with available height.
- `fitsWithoutClipping` (called `isFullyVisible` in 0.4.0, still available as an alias) requires estimated fit and a nonempty, unclipped frame. `isClippedByAncestors` includes the host boundary. Check `try result.overlaps(neighbor)` separately for positive-area overlap of clipped rectangles. Neither check establishes paint order or pixel visibility.
- A [label with zero alpha](Tests/AppKitTestingTests/ObservationContractTests.swift) can pass. Check `#expect(label.alphaValue > 0)` on the native label to catch that defect. Its ancestors can still be transparent. Use `#expect(layout.fitEstimate == .fits)` when testing sizing alone.
- `isTruncated` is `false` for estimated fit and `nil` when the cell cannot distinguish tightening, clipping and ellipsis. Never use `!= true` to assert fit. For a TextKit 1 text area, `try area.hasTruncatedGlyphs` reads actual truncated ranges. It returns `nil` for TextKit 2 and labels. An empty set of truncated ranges still permits clipping. Keep a rendering test for exact appearance.

Keep the fit assertion even when the frame is as wide as the intrinsic content. In a [drawing study](Verification/README.md#compare-label-fit-with-appkit-drawing), “Result Ready” had an intrinsic width of 81 points. The drawing still differed from the roomy reference at widths of 81, 82 and 84 points.

In a [paired layout check](Verification/README.md#migration-comparison-results), two labels each passed `fitsWithoutClipping` while their views overlapped by one point. XCUITest measured a one-point gap between their accessibility frames. Use `overlaps(_:)` for the view rectangles and a rendering test for obscured text.

## Check what a badge draws

An opaque overlay can hide a badge while passing every click through. The [Tags test](Examples/Tags/Tests/TagsTests/TagShortcutTests.swift) checks the action count, new accessible name and a solid patch of blue. Choose a point away from text, shadows and edges.

<!--
SPDX-SnippetBegin
SPDX-SnippetCopyrightText: 2026 AppKitTesting contributors
SPDX-License-Identifier: MIT-0
-->

```swift
let after = try host.byRole(.image, name: "Flagged").exactlyOne().sampleDrawing(radius: 2)
#expect(after.count == 25)
#expect(after.allSatisfy { $0.alpha == 1 && $0.blue - $0.red > 0.5 })
```

<!-- SPDX-SnippetEnd -->

The default point is the center. For another point use `at: NSPoint(x: 0.1, y: 0.5)` with fractions in `0..<1` from the top left of the full frame. Radius is 0–16 **backing pixels**. The whole square must fit inside the clipped frame. Samples are sRGB in row order from the top left. Check color ranges and opacity on each supported display scale.

This asks the host content to redraw, including overlapping siblings. Use synthetic content throughout the fixture. A [missed display update](Tests/VerificationTests/ArchiveDrawingTests.swift) can look correct during a forced redraw. Keep a visible test for updates on screen, compositing, animations and contrast.

### Catch a missing redraw request

For a view with a stable name and its own backing layer, sample the starting color. Wrap one synchronous action in `observeLayerInvalidation` and read the flags **before** forcing another redraw. In the [runnable example](Examples/Tags/Tests/TagsTests/TagStatusTests.swift), `tag` is the focused field and its delegate updates the badge.

<!--
SPDX-SnippetBegin
SPDX-SnippetCopyrightText: 2026 AppKitTesting contributors
SPDX-License-Identifier: MIT-0
-->

```swift
let status = try host.byRole(.image, name: "Availability").exactlyOne()
let before = try status.sampleDrawing()
#expect(before.allSatisfy { $0.alpha == 1 && $0.blue < 0.1 })
let pending = try host.observeLayerInvalidation(of: [status]) {
    try tag.typePrintableASCII("ui")
}
#expect(pending == [true])
#expect(try host.byRole(.textField, name: "Tag").read().value == "ui")
let after = try status.sampleDrawing()
#expect(after.allSatisfy { $0.alpha == 1 && $0.blue - $0.red > 0.5 })
```

<!-- SPDX-SnippetEnd -->

Each supplied layer must start clean. Flags are in input order. A flag can reflect another region, and a draw during the action can consume the request. Later work and changes in a parent layer can escape this check. The [save indicator comparison](Verification/README.md#replay-without-using-the-desktop) pairs a correct update with a deliberately missing one.

## Short queries and failure reports

Use `try host.button("Save")`, `try host.searchField("Find in Terminal")`, `try host.staticText("No matches")` or `try host.textArea("Document")` for one exact match. The text area query includes read-only documents. The search query includes the search field subrole. Each returns an `Element` with captured `atLookup` data. Keep a `byRole` locator for scoped queries, waiting or following a replacement.

For a component that takes a window announcement callback, supply `recorder.record` from a fresh `AnnouncementRecorder()`. Assert the ordered list from `try recorder.messages(in: host)` and the total `recorder.requestCount`. The list excludes other windows. The count includes them, even after release. If the callback supplies an AppKit priority, pass `recorder.recordWithPriority` and inspect `try recorder.requests(in: host)`. A two-argument callback leaves priority nil.

To check a particular window before dismissal, take a snapshot directly. There is no need to order it out or create a host.

<!--
SPDX-SnippetBegin
SPDX-SnippetCopyrightText: 2026 AppKitTesting contributors
SPDX-License-Identifier: MIT-0
-->

```swift
let snapshot = recorder.snapshot(for: window)
#expect(snapshot.totalCount == 2)
#expect(snapshot.requests.map(\.message) == ["Enter a tag", "Added gold"])
#expect(snapshot.otherCount == 0)
```

<!-- SPDX-SnippetEnd -->

Each read preserves duplicates and order. The recorder holds windows weakly. Requests to other or released windows count toward `otherCount`. Take a fresh snapshot after nested callbacks or cleanup while you still hold the intended window. The direct read skips isolation checks. The host methods still validate isolation.

The [Tags example](Examples/Tags/Tests/TagsTests/ValidationRecoveryTests.swift) replaces the [posting callback](Examples/Tags/Sources/Tags/TagEditor.swift) before mounting. This checks requests at that boundary. It cannot intercept `NSAccessibility.post` calls or verify VoiceOver delivery.

For Swift Testing, add the optional [AppKitTestingAssertions](Sources/AppKitTestingAssertions/AppKitTestingAssertions.docc/AppKitTestingAssertions.md) product alongside `AppKitTesting` in the [test target](Examples/Tags/Package.swift) and import both modules. A false or throwing `host.expectUI` records a nonfatal issue at the call site and attaches a redacted `AppKit.txt`. Use [`try host.requireUI` before typing](Examples/Tags/Tests/TagsTests/SearchSubmissionTests.swift) to stop on failure with the same report. Pass `layout:` to include the exact measurement that failed. For XCTest use `try host.failureReport(for: field)`. On 0.3.0, use the [copyable Swift Testing helper](https://github.com/jtlopezdev/appkit-testing-library/blob/0.3.0/Examples/Tags/Tests/TagsTests/ExpectUI.swift). [See the cookbook](Migration.md#diagnose-a-failure) for examples, privacy limits and CI capture.

## Search the API reference

The [versioned DocC site](https://jtlopezdev.github.io/appkit-testing-library/) covers both products starting with 0.4.0. Choose your version, then filter symbols in the navigator. [Browse the core API](Sources/AppKitTesting/AppKitTesting.docc/AppKitTesting.md) or [Swift Testing assertions](Sources/AppKitTestingAssertions/AppKitTestingAssertions.docc/AppKitTestingAssertions.md) in this checkout.

For an offline reference, run `make docs` at the package root. Open `.build/documentation/AppKitTesting.doccarchive` in Xcode to search the public API by name or browse by task. The optional assertions live in `.build/documentation/AppKitTestingAssertions.doccarchive`. Both archives use the sources in your checkout. See the [guarantees and limitations](Sources/AppKitTesting/AppKitTesting.docc/Guarantees.md) before moving a journey into a component test.

## Compatibility contracts

Choose an assertion by asking what the library controls. For example, consider `try save.press(requiringCenterHit: true)` on a native button in a hidden host.

| Contract | What you can test |
| --- | --- |
| Guaranteed | The library checks the local route and center hit before requesting one press. Verify the resulting action count and saved value separately. |
| Platform-dependent | AppKit supplies the hit and tracking results. The strict check can refuse a button that a real click would activate. |
| Unsupported | A quiet press cannot establish physical mouse tracking or delivery through the running app. Use XCUITest for those claims. |

An error can follow a callback. Inspect the effect before taking another action. `make capabilities` prints the [contract for each action and observation](capabilities.json) under `compatibility.contracts`. Each entry lists the operations it `covers` and the limits of the guarantee.

[`make compatibility`](Verification/README.md#check-compatibility-across-recorded-environments) checks the shared behavior and the exact platform differences in the saved comparisons. Strict cross-version review is a separate check.

## Choose the interaction that matches the claim

| Operation | What it exercises | What to check |
| --- | --- | --- |
| `element.press()` | Native `performClick` for buttons, checkboxes, switches and radio buttons, or a virtual AX action | Check changed state and feedback. A configured action needs an explicit target. |
| `element.requestAdjustment(.increment)` or `.requestAdjustment(.decrement)` | One native slider adjustment | Verify the new `value` and downstream effects. The result’s `appKitReportedSuccess` can be false after delivery. Never retry based on it. |
| `element.performAccessibilityPress()` | The standard accessibility Press action on a custom NSView or virtual button | A refusal throws even if the handler fired. Never retry automatically. |
| `element.sendMouse(.click)` | Direct down and up calls on an opted-in custom button view | Check the effect of a release inside and outside the button. |
| `element.sendMouse(.drag(through: [middle, end]))` | One drag event at each listed point, then release at the last point | An empty path throws before mouse-down. |
| `element.sendMouse(.linearDrag(to: end, steps: 5))` | Evenly spaced drag events from the same custom button's center to a point in host coordinates | Verify intermediate behavior and the release. Step count controls position, with no timing guarantee. |
| `element.sendMouse(.doubleClick)` | Two down/up pairs with click counts 1 and 2 on the same opted-in view | Verify the selected and opened records separately. Use XCUITest for gesture recognition. |
| `element.geometry` | Frame, clipped bounds and `centerHit` | Check for `.target`. A `.descendant` hit is inconclusive, and `.missed` means the center failed a local check. Use `requiringCenterHit: true` on `press` or `focus` to reject a cover that appears [during layout or an accessibility read](Tests/AppKitTestingTests/CenterValidationTests.swift). |
| `element.focus()` | Request keyboard focus for an editable text control, a table, an outline or a custom text area | Check `try element.isFocused`. A field uses its shared editor. A custom text area receives keys directly. |
| `element.placeCaretAtCenter()` | Focus if needed and one insertion point request at the hit-tested center of a plain field or text view | Check the UTF-16 offset and the next edit. This sends no mouse events. |
| `element.placeCaretAtCenter(requiringStableIndex: true)` | Check the insertion line and neighboring indices. Refuse the empty line after a final line break | A refusal leaves any focus change in place. Use a visible test for an ambiguous boundary. |
| `element.selectAllText()` | Select All on this control's focused native editor | Check the full selection and the replacement. Test Command-A routing in the visible app. |
| `element.typePrintableASCII("aaB!")` | Printable US ASCII while this exact recipient retains focus | Stops on a detected transfer, including one between down and up. Check for a partial edit. |
| `host.typePrintableASCII("aaB!")` | Printable US ASCII key-down and key-up events following the current responder | Verify repeated input, delegate effects and the resulting value. |
| `host.pressKey(.leftArrow, modifiers: .shift)` | Editing keys including arrows, Tab, Return, Escape, Home, End and both deletes | Read `try element.textSelection` for the primary AX text and UTF-16 range. |
| `host.pressKey(.rightArrow, modifiers: [.command, .shift])` | Command-arrow navigation in an editable text view or field editor | Inspect the selection before replacing text. See the [tag editing example](Examples/Tags/Tests/TagsTests/TagSelectionTests.swift). |
| `host.insertText("café")` | One Unicode commit through the focused text input client | Check [the value and selection](Examples/Tags/Tests/TagsTests/TagSelectionTests.swift). Input method composition requires a real session. |
| `host.performKeyEquivalent(.leftArrow, modifiers: .command)` | The focused responder's answer to one key equivalent | Check both the effect and the returned Boolean. |
| `element.performKeyEquivalent(.return)` or `element.performKeyEquivalent(command: "s")` | A native button's own key equivalent | Verify that its shortcut activated the intended action exactly once. |
| `element.performWindowKeyEquivalent(command: "k")` | The hidden window's answer for a unique button binding | Check which view acted. Another view can intercept the letter. |
| `host.performWindowKeyEquivalent(commandArrow: .leftArrow)` | The hidden window's answer while an editor has focus | Check the selection, interception count and next edit. A refusal ends the offer. |

For a [settings panel](Tests/AppKitTestingTests/SettingsTests.swift), find an `NSSwitch` with `host.byRole(.button, name: "Updates", subrole: .switch)`. After pressing it, compare a fresh `checkState` with `.on`, `.off`, `.mixed` or the control’s own `state`. A missing reading is `nil`. Sliders use `.slider`. Read a stepper’s value with `.incrementor`. A single-selection segmented control can expose `.radioButton` children in a `.radioGroup`. You can check their state. Activating a stepper or segment can end a Swift test run early, so the host refuses it.

`host.typePrintableASCII`, `pressKey` and `insertText` use the current content responder. Two fields can use the same editor, so the [input checks](Tests/AppKitTestingTests/InputValidationTests.swift) also verify its client, editability and enabled state. The host checks the [responder chain](Tests/AppKitTestingTests/KeyboardBoundaryTests.swift) up to the window before each event, including key-up. It rejects cycles, routes into another window, and routes through steppers, segments or pop-up buttons. A later target lookup can also [move an earlier recipient](Tests/AppKitTestingTests/VirtualRouteTests.swift) into a different window. Check action counts as well as the error when testing rejection. An error after key-down may leave a partial edit. Never retry the action.

When an editor has marked text, one `insertText` call can trigger several delegate checks. Rejecting a proposed change sometimes left the same string with a different selection. One delegate even allowed deletion without a change notification. Check what the editor contains and which text is selected before the next input.

**Borrow a prepared window.** Use `let prepared = try PreparedWindow(window)` and `defer { prepared.host.close() }` with a hidden, fixture-owned window. For key events create it with `defer: false`. For an unpresented alert call `alert.layout()` first, then inspect `try prepared.buttons(in: alert)` in response order. Check enabled, default and destructive states separately from accessible names. See the [Tags example](Examples/Tags/Tests/TagsTests/TagsPreparedAlertTests.swift). Only a presented sheet can prove delivery and dismissal.

**Check a decision before presenting a sheet.** Inject a presenter into your fixture. At that boundary call `let request = try prepared.captureAlert(alert, for: owner, escapeResponse: escape, completion: completion)` on the prepared owner. Check `message`, `informativeText`, the caller’s `escapeResponse` and the ordered `buttons`. Use `try request.respond(at: 1)` for the second button and assert the effect on the model. Each request accepts one attempt, even if it throws. The library lays out the hidden alert and calls the supplied completion for a valid choice. Keep both windows hidden and open. Use a visible test for Escape routing, presentation and dismissal.

**Check an implicit Select All binding.** Focus an editable field and leave some text unselected. Keep the detached root menu alive and use `try prepared.verifySelectAll(item, in: field)` with its original Command-A item. The [command tests](Tests/AppKitTestingTests/PreparedCommandTests.swift) check the unique, enabled binding with no explicit target. An isolated menu sends Select All directly to the current field editor and the host checks for a full selection with unchanged text. Check the replacement edit too. A visible test still needs to cover AppKit’s choice of target, menu validation and shortcut precedence.

For a selectable, plain read-only scroll document use `try prepared.focusForReading(text)` followed by `let page = try prepared.navigate(.end, in: text)`. Check `page.visible.maxY` against `page.document.maxY` even when the selection stays still. Existing editing and focus APIs retain their restrictions.

For an explicitly targeted button in a window whose handlers you control, use `try prepared.verify(.init("l", keyCode: 37, modifiers: [.command, .option], characters: "¬"), button: wrap) { wrap.state == .off }`. Start with the opposite state and check the actual destination. The [routing tests](Tests/AppKitTestingTests/PreparedWindowRoutingTests.swift) show how two controls can produce the same effect.

**Check a command without a shortcut.** Keep the fixture's menu tree detached. Use `let command = try prepared.menuItem(item, in: root, target: controller)` and inspect `title`, `state`, `enabled` and `hidden`. Automatic menus consult only the explicit target's menu or UI validator. A disabled native item stays disabled. Changing the validation mode, tag or represented object invalidates the offer. Check mutable payload contents in your fixture. The helper leaves sibling items and the installed menu alone. Call `try command.activate { controller.savedCount == 1 }` once and inspect a fresh snapshot for any changes. The [Tags example](Examples/Tags/Tests/TagsTests/TagShortcutTests.swift) checks the new badge after native item dispatch. Keep delegates and actions local. A failure can follow delivery. Never retry. Use a visible test for menu presentation, implicit targets and application routing.

**Test the detached menu from its root.** Keep the production menu tree detached and pass its root to `try prepared.verify(.init("f", keyCode: 3), in: root, item: find, target: controller) { try field.isFocused }`. Omitting `in: root` starts at the item's own menu and can miss a shortcut [swallowed by a parent](Verification/MoonRabbit/README.md#check-the-detached-root). Both forms require a unique binding across the tree, an enabled and visible path, one matching pair of AppKit action notifications, a true handler result and the observed effect. An error can follow delivery. Never retry. Keep all targets and validation callbacks local. Use a visible test for application routing and implicit target selection.

For a shifted letter pass `.init("G", keyCode: 5, modifiers: [.command, .shift])`. By default the event carries `"g"` in `characters` and `"G"` in `charactersIgnoringModifiers`. An uppercase shortcut without Shift is invalid. Supply the produced character explicitly for Option. Use `try PreparedWindow.Shortcut(commandArrow: .upArrow, extendingSelection: true)` for Shift-Command-Up.

Set the [menu item's key](Examples/Tags/Tests/TagsTests/TagShortcutTests.swift) to uppercase for a shifted letter. In [Moon Rabbit's detached File menu](Verification/MoonRabbit/README.md#separate-key-matching-from-export), a lowercase `s` with an explicit Shift mask declined Shift-Command-S and matched plain Command-S. The verifier counts that item as a competitor for the plain shortcut. It checks the original key and mask at dispatch and after the effect. It never rewrites a binding or tries a second spelling.

**Choose the keyboard destination explicitly.** `host.performKeyEquivalent` offers a key to the focused responder. `element.performKeyEquivalent` offers it directly to a native button. Neither searches the menu, sends a key-up or retries a refusal. A responder can act and still return `false`. Check the effect every time. The [default button example](Examples/Tags/Tests/TagsTests/ButtonShortcutTests.swift) catches a missing Return binding that a successful `press()` would miss.

Both operations refuse nested controls and custom shortcut handlers. A passive text label directly inside a button is allowed if it takes no focus, editing or selection, and neither it nor its cell has a target or action.

**Keep the original recipient.** After dismissing Find, type through the original pane’s handle without requesting focus. Even matching focus before and after the string can miss a transfer during typing. In [Moon Rabbit](Verification/MoonRabbit/README.md#check-the-next-destination), a temporary change sent the middle letter of `abc` to another shell. The element check stopped after `a`. Owned windows record changes through `makeFirstResponder` even inside a single event. Borrowed windows check at event boundaries. Inspect both destinations for forwarding inside a handler.

**Check for interception.** On fresh fixtures, offer a US Command letter through the button’s window or a Command-arrow through a focused editor’s window. Shift is optional. These offers require a unique explicitly targeted button for a letter and no matching button for an editor arrow. Window offers exclude pop-ups, steppers and segmented controls anywhere in the content. The window can answer `true` without the intended action running. No offer continues to a menu or sends a fallback key. In [replay](Verification/README.md#replay-without-using-the-desktop) this catches a parent taking Command-K and another editor taking Command-Left before the focused field can move the caret.

**Check where Shift is read.** With `try host.pressKey(.return, modifiers: .shift)`, [the responder](Tests/AppKitTestingTests/KeyboardBoundaryTests.swift) receives Shift in `event.modifierFlags`. The host calls it directly. A delegate reading `NSApp.currentEvent` may see nil or an unrelated event. If Find chooses direction that way, send Shift-Return in a visible app test and check that the previous match is selected. [Test the Next and Previous buttons separately](Migration.md#catch-a-reversed-find-action).

**Check that the window leaves a menu shortcut alone.** In a fresh [Tags fixture](Examples/Tags/Tests/TagsTests/TagStatusTests.swift) with a focused tag field, offer Command-S to the window once. The check requires refusal, the original focus and the supplied condition. Check the next edit too.

<!--
SPDX-SnippetBegin
SPDX-SnippetCopyrightText: 2026 AppKitTesting contributors
SPDX-License-Identifier: MIT-0
-->

```swift
try tag.verifyWindowDeclines(command: "s") {
    try host.byRole(.textField, name: "Tag").read().value == "ui"
}
try tag.typePrintableASCII("x")
#expect(try host.byRole(.textField, name: "Tag").read().value == "uix")
```

<!-- SPDX-SnippetEnd -->

Use local handlers, no matching content button and a US Command letter with optional Shift. The probe excludes C, V and X and the same tracking controls as the other window offers. Test the detached menu on a separate fixture. In [the label editor](Tests/VerificationTests/HiddenLabel.swift) a sibling intercepted Command-A. The test checks the actual window answer with `try original.performFocusedWindowKeyEquivalent(command: "a")`, the interception count, the selection and the next edit. A handler can increment the counter and still decline. The [Tags example](Examples/Tags/Tests/TagsTests/TagStatusTests.swift) checks consumption and refusal in separate fixtures. Keep a visible test for key-window choice and installed menus.

**Return can run an action before or after a field commits.** In the [shortcut comparison](Verification/README.md#return-can-reach-the-button-with-a-different-committed-value), `button.performKeyEquivalent(.return)` ran Review while the field was still editing. `host.pressKey(.return)` committed the field and selected its text without running Review. The foreground application committed the field first and then ran Review. Test the binding and the commit separately on fresh fixtures. Keep a visible Return test when their order matters.

For a Command binding, `"s"` means Command-S, `"S"` means Command-Shift-S and `"!"` means Command-Shift-1 on the US layout. In the [visible comparison](Verification/README.md#button-shortcuts), a parent view consumed Command-K before the button saw it. A direct button test alone would have missed that bug.

**Focus and a click can place the caret differently.** In the [order form](Tests/VerificationTests/HiddenOrder.swift), typing `x` after focusing a field containing `seed` produced `x`. Typing after a center click produced `seedx`. On a fresh order, `placeCaretAtCenter()` also produced `seedx` with zero mouse-downs. An explicit Right Arrow before typing gave `seedx` in both drivers on a second field. Verify the selection or express the navigation you intend before editing existing content. `textSelection` rechecks the original query, focus, range and full UTF-16 value. If a callback [selects another occurrence of the same word](Tests/AppKitTestingTests/SelectionStabilityTests.swift), the read can throw `.stale`. Check the result of the next edit too.

**A selection can change while a getter is returning.** For a native text view or focused field editor, `textSelection` compares native ranges and affinity across the read and [rejects a selection notification even if the range returns](Tests/AppKitTestingTests/SelectionReentryTests.swift). A silent change and return between samples can escape detection. In a [wrapped terminal](Verification/MoonRabbit/README.md#which-selection-survives-a-repaint), the accessible range can omit newlines present in the native range. The returned selection uses accessible offsets. Comparing two selections with `==` checks the range, observed affinity and exact UTF-16 units, so `Å` (U+00C5) and `Å` (U+212B) differ.

**Sample an ordinary focused editor.** Use `sampleSelection(during:)` around one synchronous operation. In [Tags](Examples/Tags/Tests/TagsTests/TagSelectionTests.swift) the insertion point starts just after the last emoji.

```swift
let samples = try input.sampleSelection {
    try host.pressKey(.leftArrow, modifiers: .shift)
}
#expect(samples.observedRangeChange)
#expect(!samples.skippedGetterHint)
let selection = try input.textSelection
#expect(selection.text == "🌱")
```

The sampler compares the full ordered list of native ranges and the affinity with their starting values. `observedRangeChange` includes secondary ranges. `observedAffinityChange` can catch a change even at the same offset. Neither flag says how often the selection moved. Wrap a suspect getter or callback the same way. A difference with identical endpoints is evidence of an intermediate change. The sampler does not invalidate the getter’s own result.

**Equal samples cannot prove continuity.** `intermediateCount` counts full samples during the operation, including duplicates. Each display, layout or TextKit callback only prompts a read. AppKit can coalesce or skip callbacks. The sampler compares two reads at each endpoint. If they disagree, it throws `.stale`. This can happen before the operation starts or after it runs once.

In a [layer-backed TextKit 1 editor](Verification/README.md#interrupt-each-selection-callback), requests to redraw a rectangle can expose an intermediate selection, even with a redraw already pending. In [Moon Rabbit’s full terminal](Verification/MoonRabbit/README.md#sample-without-a-reporting-editor) the sampler saw all nine nonempty range changes on the tested system. A caret move and two affinity-only changes escaped when the writer immediately restored the selection. Moves between [passages without glyph layout](Verification/README.md#separate-viewport-clipping-from-glyph-layout) also escaped.

If the operation runs a nested main loop in a common mode, the sampler can read at its phases. It never drives the loop. In [Moon Rabbit’s timing study](Verification/MoonRabbit/README.md#vary-the-timing-of-the-restore) all three changes became observable when they lasted across a tracking-loop boundary. Two callbacks queued together still escaped. Keep the original timing in your test. Inserting an extra turn can hide the problem.

A [formatting edit within one callback](Verification/MoonRabbit/README.md#inside-a-single-phase) can expose an intermediate selection when TextKit processes the edit before the restore. A batched edit processed later can miss it. A getter can also form an old answer, change the selection and return that answer. A second sample can catch the change if it is still present.

Inspect `skippedGetterHint` separately. It means a callback arrived while the sampler was reading native ranges or affinity on this editor. The sampler avoids recursively calling the getter. A hint during confirmation can prompt one extra sample after the getter returns. The skipped instant still counts as a gap. Even an unchanged editor can produce this signal. A complete departure and return inside a getter can also leave all three flags false.

**A getter can change state after forming its last answer.** For a single native range the sampler can also check the text input client’s `selectedRange()`. A conflict at an endpoint throws `.stale`. During delivery a conflicting primary range needs confirmation from the full list. The sampler can use the extra sample for this check. It throws `.stale` if the conflict remains unresolved.

In [Moon Rabbit’s confirmation study](Verification/MoonRabbit/README.md#challenge-the-confirmation-read) these checks caught a caret move, a move between identical wrapped passages and an added secondary range on the second read. Both affinity-only changes still escaped at the end. A change on the starting read could first appear as a later difference. A flag cannot establish that the operation caused a change or that the starting selection was safe to overwrite.

Sampling calls fixture getters synchronously. Keep them reentrant and free of side effects. A getter that enters a monitored loop or starts another sample of this editor during a native sample can cause `.unsupported`. A change of focus, access, storage or observed layer can also cause an error after delivery. Never retry the input. Verify the final accessible selection and next edit independently.

If you control the editor, [report silent changes](Examples/Tags/Tests/TagsTests/TagSelectionTests.swift) as they happen. In a test subclass of `NSTextView`, compare the full installed selection on each side of the native setter. A request alone can be refused.

```swift
override func setSelectedRanges(
    _ ranges: [NSValue], affinity: NSSelectionAffinity, stillSelecting: Bool
) {
    let before = super.selectedRanges
    let side = super.selectionAffinity
    super.setSelectedRanges(ranges, affinity: affinity, stillSelecting: stillSelecting)
    if before != super.selectedRanges || side != super.selectionAffinity {
        Element.TextSelection.reportChange(in: self)
    }
}
```

Call on the main actor before returning to the reader. For a field, pass its actual field editor. All `textSelection` reads observing that editor become stale. A selection action interrupted during its final confirmation can throw `.rejected` after delivery. Inspect the result before proceeding. The report sends no selection notification to the app and has no effect on later reads. It covers only the paths your fixture reports. See the [callback sweep](Verification/README.md#interrupt-each-selection-callback) and [Moon Rabbit study](Verification/MoonRabbit/README.md#detect-silent-selection-returns).

**Check the next movement to identify the active end.** `selection.nativeAffinity` reports the text view’s affinity, or `nil` without a native editor. It can distinguish two sides of a wrap. In [both TextKit engines](Tests/AppKitTestingTests/SelectionAffinityTests.swift), Shift–Left selected an emoji. Another editor received the same range and affinity. The snapshots compared equal even after a resize. Shift–Right collapsed the keyboard selection and extended the other through a decomposed accent. Typing then changed different text. In the [Moon Rabbit reflow study](Verification/MoonRabbit/README.md#what-survives-a-rewrap-or-a-child-write), two native caret positions even shared one accessible offset.

Even [reinstalling the same range and affinity](Tests/AppKitTestingTests/SelectionTrackingTests.swift) can reset which end moves. The comparison above cannot detect that. When your requirement is that no writer intervened, also report a confirmed reinstallation. A rejected read then tells you a write occurred. Use the next key and resulting edit to check its effect.

For a [center insertion](Tests/AppKitTestingTests/CaretTests.swift), `placeCaretAtCenter()` asks the active editor for its insertion index in the current layout and checks that the caret has downstream affinity. Short left-aligned text can put the caret at the end. Right alignment can put it at the beginning. With natural alignment, mirroring the interface changed the same edit from `macOS` to `OSmac`. Use the [tag example](Examples/Tags/Tests/TagsTests/TagSelectionTests.swift) to compare insertion with a full replacement using `selectAllText()`. Center placement requires a plain editor. A field that allows editing text attributes also needs a visible click. Both operations reject secure or restricted selections. They check for a single range, no marked text and matching native and accessible text before and after delivery. A failed request can leave a new composition, a focus change or an earlier commit in place. Inspect the result before taking another action.

**A click can choose a different character.** In a centered field containing `abc`, a real click followed by `x` produced `axbc`. The editor's center index produced `abxc`. The `placeCaretAtCenter(requiringStableIndex: true)` option refused this case before requesting a selection. It also refuses the position after a final line break, explicit direction controls and text mixing right-to-left letters with left-to-right letters or digits. Some of these clicks would agree. If it throws, inspect the state and move the scenario to a visible test. Never retry an input.

**Check the edit and the commit separately.** With [Cocoa bindings](Examples/Tags/Tests/TagsTests/BoundFieldTests.swift), the same typed tag enabled Add immediately with continuous updates and only after Tab with deferred updates. In a [formatted field](Tests/AppKitTestingTests/FormattedFieldTests.swift), reading the control's `stringValue` or `objectValue` between keys changed the text and caret on the tested Mac. Inspect the fresh element and selection while editing, then verify the formatted result and model after commit.

In the [bound button example](Examples/Tags/Tests/TagsTests/BoundShortcutTests.swift), Review reads the model at the moment it runs. With deferred updates, the visible click and the quiet press both saw the old value. A visible Return gave Review the new value. A direct offer to the button still gave it the old value. Inserting Tab in every test can hide a broken submission.

**Check where Tab lands.** Use `host.pressKey(.tab)` to move forward and `host.pressKey(.tab, modifiers: .shift)` to move backward. A field can commit before another field accepts focus. Keep the [key-view loop](Tests/AppKitTestingTests/TabRouteTests.swift) inside the hosted content. For Tab and Shift-Tab the host checks all linked views in that direction, including hidden and disabled ones. A foreign link can throw `.isolation` and a change during validation can throw `.stale`. Check the commit, focus and the effect of the next keystroke. AppKit still chooses the destination.

A field can transfer focus to a button. Once an `NSButton` or subclass is first responder, [`pressKey` refuses Tab and Shift-Tab](Tests/AppKitTestingTests/ButtonTabBoundaryTests.swift), including Option variants, with `.unsupported` before key-down. Use a visible test to navigate from the button. Also check Option-Shift-Tab in a multiline editor visibly. Direct delivery can insert U+0019 where a visible window inserts a tab (U+0009).

**Give Undo a boundary.** Consecutive calls can share an AppKit undo group. In the [tag correction example](Examples/Tags/Tests/TagsTests/UndoTests.swift), typing `cat` and replacing the last letter immediately made Undo clear the whole tag. With the editor's event-based undo manager, waiting for `groupingLevel == 0` after the initial typing and before the correction let Undo restore `cat` and Redo restore `car`. Test the edited value, selection and history after each action. Use a visible test for the Edit menu and Command-Z.

**Undo can restore the text and leave a different selection.** In the [caption comparison](Verification/README.md#caption-history), TextKit 1 selected the restored `t` in both windows. TextKit 2 selected it in the focused key window. In the hidden window TextKit 2 left the caret after `cat` and sent no text change notification for Undo. Keep a visible test if the next edit or a preview depends on that behavior.

For line or document boundaries, `pressKey` accepts Command with an arrow and optional Shift in an editable text view or field editor. The editor receives one key-down and no key-up, as observed with XCUITest. This tests the editor's response once the key reaches it. In the [revision editor](Verification/README.md#revision-editor), an inactive view intercepted Command-Left before it reached a heading. The next character appeared at the opposite end of the heading. Keep a visible test for this routing and for [navigation while suggestions are open](Verification/README.md#when-the-visible-test-passed-and-the-comparison-failed). The comparison heading has automatic text completion disabled. The library does not change this setting.

Down in a combo box or Command-Down in a search field with a menu can present a popup. [The host refuses both](Tests/AppKitTestingTests/CommandNavigationTests.swift), including when offered as key equivalents or forwarded along the responder chain. Use a visible test to open a list, menu or `NSPopUpButton`.

Changing focus can dispatch a [pending incremental search](Tests/AppKitTestingTests/SearchFocusTests.swift) even with `sendsActionOnEndEditing` disabled. The host checks that route before changing focus. Keep the target local for the entire search. Rejecting a later input cannot cancel a callback queued by earlier typing.

Escape can use the search field's separate cancel button target. The host checks that route before sending the key. On the tested system a single Escape key-down produced two empty-string actions on a field with `sendsWholeSearchString` enabled. In incremental mode, typing and pressing Return also produced two callbacks for the same text. The [search example](Examples/Tags/Tests/TagsTests/SearchSubmissionTests.swift) checks that the app starts only one lookup while a matching request is pending and accepts the same query again after completion.

Arrow events include both [function](https://developer.apple.com/documentation/appkit/nsevent/modifierflags-swift.struct/function) and [numericPad](https://developer.apple.com/documentation/appkit/nsevent/modifierflags-swift.struct/numericpad) by default. The XCUITest driver on macOS 27.2.1 with Xcode 27.2 omitted `numericPad` on the arrows we measured. For handlers that inspect modifier flags, test a fresh fixture with `host.arrowKeysIncludeNumericPad = false` too. This affects `pressKey`, `performKeyEquivalent`, `performWindowKeyEquivalent` and prepared arrow shortcuts. The [table example](Examples/Tags/Tests/TagsTests/TableKeyboardTests.swift) runs both variants.

## Test a custom mouse handler

An accessibility action and a mouse handler can disagree. For a custom button view that handles events synchronously, add `extension MyButton: LocalMouseEventTarget {}` in the test target. Review its handlers first. They must return without entering a tracking loop, forwarding events, presenting a window, moving the cursor or using the general pasteboard. Keep native controls and gesture recognizers in visible tests for pointer behavior.

The [working example](Examples/Tags/Tests/TagsTests/MouseHandlerTests.swift) checks that releasing outside cancels removal. `try button.sendMouse(.click)` calls the view's own `mouseDown` and `mouseUp` at its hit-tested center. Use `try button.sendMouse(.drag(through: [point]))` to drag and release there. An empty path throws before mouse-down. Each point is in host content coordinates. All events go to the original receiver, even over another view. A missing override, ambiguous hit or invalid path prevents the first event. If the host moves a requested drag point or clips it out of bounds, delivery stops before using that point. A failure during delivery can leave a partial sequence. Discard that fixture.

A single destination skips intermediate positions. In the [transfer test](Tests/AppKitTestingTests/LinearDragTests.swift), one point reached the other button but missed the lane between them. `try button.sendMouse(.linearDrag(to: end, steps: 12), modifiers: .option)` visited the lane and copied the item. Choose 1–256 steps for a straight line to a different point. The last drag and release use the endpoint. Use an explicit list for a curved path.

For Shift, Command or Option, use `try button.sendMouse(.click, modifiers: .shift)`. The flags travel on each event in that sequence. `try button.sendMouse(.doubleClick, modifiers: [.option, .shift])` delivers two down/up pairs with click counts `1, 1, 2, 2`. If the first release moves, covers, disables or replaces the button, the second pair can fail. [The gallery](Tests/VerificationTests/HiddenGallery.swift) checks event details, selection and which item opens. Two separate `sendMouse(.click)` calls each use click count 1.

When the hosted window sets `ignoresMouseEvents`, geometry reports a missed center. Strict presses and focus, center caret placement and direct mouse handlers refuse delivery. A change during a sequence can leave earlier events delivered. Keyboard and semantic actions remain available.

The host [rechecks the original scope](Tests/AppKitTestingTests/MouseValidationTests.swift) around gesture inspection for each event. Before each mouse-down it checks for a reused row or a new cover between two center hits. This can be expensive for a long path. The host leaves the cursor and event queue alone. It does not establish normal window routing, automatic focus transfer, drag-and-drop, event timing or gesture recognition. The [regressions](Tests/AppKitTestingTests/MouseTests.swift) check the handler calls and resulting UI.

## Test a table

For native keyboard navigation, call `try table.focus()` and verify `try table.isFocused`. Send arrow keys with `host.pressKey` or [type a prefix](Examples/Tags/Tests/TagsTests/TableKeyboardTests.swift) with `host.typePrintableASCII`. The host leaves selection, scrolling and [outline expansion](Tests/AppKitTestingTests/OutlineTests.swift) to AppKit. A table driven by a search field instead needs focus on that field.

[This recipe](Tests/VerificationTests/RecipeTests.swift) starts with the [space picker](Tests/VerificationTests/Form/SpacePicker.swift) mounted as `host`. Search for `a`, move to the second Atlas, then narrow to `at`. Check the owner before committing the selection.

<!--
SPDX-SnippetBegin
SPDX-SnippetCopyrightText: 2026 AppKitTesting contributors
SPDX-License-Identifier: MIT-0
-->

```swift
let filter = host.byRole(.textField, name: "Filter spaces", subrole: .searchField)
try filter.exactlyOne().focus()
try host.typePrintableASCII("a")
try host.pressKey(.downArrow)
try host.pressKey(.downArrow)
try host.typePrintableASCII("t")

let spaces = host.byRole(.table, name: "Spaces")
let result = try await spaces.waitForTable { table in
    table.axRowCount == 2 && table.axSelectedRowIndexes == [1]
        && table.nativeSelectedRowIndexes == [1]
        && table.visibleRows.first { $0.index == 1 }?.staticTexts == ["Atlas", "Work"]
}
#expect(result.nativeRowCount == 2)
try host.pressKey(.return)
_ = try await host.byRole(.staticText, name: "Opened 1 Work").wait()
```

<!-- SPDX-SnippetEnd -->

`tableSnapshot` reads AX row count and selection separately from native count and selection. It asks AppKit to lay out missing viewport rows after a reload. It neither scrolls nor requests offscreen cells. Mounted row text comes from those row views' accessible descendants. Equal indexes alone cannot tell you which record opened. [The picker](Tests/VerificationTests/HiddenPicker.swift) checks both the selected row and the resulting action.

To check for an empty result set, assert both row counts. The [clipping test](Tests/AppKitTestingTests/TableTests.swift) had no visible rows while the table still held 12 records and row 8 remained selected.

In the [parts inventory](Verification/README.md#parts-inventory), Home and End scroll without moving the selection. The foreground table kept moving after XCUITest returned from the key. Check the settled viewport and the selected record separately. After shipping, a correct receipt could accompany the wrong stock values.

After filtering, AppKit may clamp the old scroll position to the new end of the list. The snapshot resolves that position before reading cells. It reads the mounted content twice and rechecks AX rows and selection. Observed changes to a row, selection or viewport can throw `.stale`. A stable disagreement between native and accessible selection remains available to assert. Changes between observations can still go undetected. Wait for the producer to finish and make a new observation. Never repeat the input that started the update.

For remote results, wait for the expected contents. After delivering any outstanding older response, read the table again. A wait can succeed before a stale response overwrites it. The [contact search](Tests/VerificationTests/HiddenDirectory.swift) waits for two replies in reverse order. In one fault, both Alex rows, the selected index and the preview stay correct. Only the ID of the opened contact exposes the stale result.

## Diagnose an accessibility failure

- `try element.customActionNames` lists named custom actions in order, including duplicates on disabled controls. It returns `[]` for none. It rechecks access and scope around the read, throws `.unsupported` for denied access and rejects a replaced or newly ambiguous control. The [copyable example](Examples/Tags/Tests/TagsTests/CustomActionTests.swift) shows how to find the exposed cell. This API never invokes a handler. `performAccessibilityPress()` sends the standard Press action. It cannot run a named action. See the [cell and selector tests](Tests/AppKitTestingTests/CustomActionTests.swift).
- `try host.requireAccessibleNames(for: .button)` requires at least one button and a nonblank name on every button, including disabled ones. Add `within:` for a narrower scope. Check important wording with exact name queries.
- `try host.debugTree()` shows roles, names, state and focus. `try host.snapshot()` returns a Codable hierarchy. Both omit editable contents. Labels, identifiers and static text remain visible, so use synthetic data. If you keep encoded snapshots across package updates, record the package revision with them. The diagnostic format has no independent version number.
- For Swift Testing, bind a fresh observation before comparing its properties. For example, `let state = try tag.read()` followed by `#expect(state.value == "swift")` can show the actual text where an inline throwing expression reports only `false`. The mirrors for handles and observations omit text and native objects. Explicit comparisons can print the values you compare.
- Inspect `candidate.snapshot.role` and `candidate.snapshot.subrole` using AppKit types. A candidate includes only its own snapshot. Its `omittedChildren` counts skipped direct children. Use `host.snapshot()` for the tree.
- `AppKitTestError.reason` is stable for assertions. `candidates` includes up to five matches or alternatives and their named ancestors. `suggestedQuery` offers a unique refinement of a duplicate in the observed hierarchy. A [switch and button with the same name](Examples/Tags/Tests/TagsTests/AlertPreferencesTests.swift) can be distinguished by subrole. Cycles or conflicting parent links suppress ancestor paths and scoped suggestions. Inspect the [diagnostics tests](Tests/AppKitTestingTests/DiagnosticTests.swift).

## Check for a blocked main actor

Wrap one operation in `try await host.requireResponsiveness(maximumGap: .milliseconds(250)) { try save.press() }`. Include any wait for the result inside the closure. Assert the effect separately. A slow network response can leave the main actor available throughout, while a synchronous handler can block it even if the final label looks right.

The [sampler](Tests/AppKitTestingTests/ResponsivenessTests.swift) checks scheduling gaps from entry through return. If the operation succeeds and a gap exceeded the limit, `.unresponsive` reports the largest gap and the limit. A thrown operation error, including a timeout, takes precedence. Cancellation and isolation checks also run before the timing assertion. It samples every quarter of the limit, bounded to 1–10 ms. Choose a generous budget and run latency-sensitive tests separately. The [tag editor example](Examples/Tags/Tests/TagsTests/ResponsivenessTests.swift) observes the UI for longer than the gap limit. Other work on the main actor counts. This check cannot interrupt a hang or measure rendering and input latency.

## Decide which tests to keep visible

For Find, [pair the hidden search test with a short keyboard journey](Verification/README.md#pair-a-search-test-with-a-keyboard-journey). Check selection and duplicate feedback locally. Let the running app route ⌘F and the first key after dismissal.

Use a quiet test for the behavior your component owns. Check the visible state and the value sent to the model. A correct confirmation can hide an uncleared field or a change to the wrong record.

Use XCUITest for application launch, key windows, menus, shortcuts, sheets, real clicks and gestures, input methods and rendering. Verify keyboard navigation and VoiceOver in the running app.

For example, the [settings test](Tests/VerificationTests/HiddenSettings.swift) presses an accessible button and checks the preview. The [visible test](Verification/UITests/VisibleSettings.swift) double-clicks the view to verify the gesture recognizer.

The [Transmission controller example](Verification/Independent/README.md) shows why the submitted value matters. The rename fields looked correct even when the controller sent the old filename.

## Run the package tests

From this checkout, run `make examples` to try the consumer tests or `make check` for the full quiet suite. The suite includes `make replay`, which compares a fresh hidden run with all twelve saved recordings. It does not operate the desktop.

`make lint` and `make check` run `swift format` and [SwiftLint](.swiftlint.yml). The first lint run downloads the pinned SwiftLint release from GitHub, verifies its SHA-256 digest and caches it in `.build`. Building and testing either Swift package directly requires no linter.

Run `make capabilities` to list supported queries, actions and commands. See the [verification guide](Verification/README.md) for the tested configurations and limitations. Only run `make compare` with permission to use an exclusive, unlocked Mac session. It launches a visible app and uses the pointer and keyboard.

## Publishing a release

GitHub Pages uses GitHub Actions as its publishing source. After release processing on main, the [macOS workflow](.github/workflows/macos.yml) builds both products from each merged version tag since 0.4.0. Only the deployment job has Pages write permission. To preview, fetch tags and run `make docs-site`. Serve `.build/docs-site` locally and open `/appkit-testing-library/`. Local previews also include the working tree under `development`.

Choose at most one [release label](https://github.com/jtlopezdev/appkit-testing-library/labels?q=release%3A) on the PR. Compatible package fixes default to a patch. The **Release** check previews the choice and updates when labels change.

| PR label | Example after 0.5.0 | Use for |
| --- | --- | --- |
| `release:patch` or no label | 0.5.1 | Compatible fixes |
| `release:minor` | 0.6.0 | Features or changes to the 0.x contract |
| `release:major` | 1.0.0 | An intentional first stable release, then breaking changes |
| `release:none` | No release | CI, maintenance or a change to defer |

CI, docs and test changes alone skip publication automatically. After [macOS checks](https://github.com/jtlopezdev/appkit-testing-library/actions/workflows/macos.yml) pass on `main`, [Release Drafter](.github/release-drafter.yml) selects the version and GitHub Actions publishes it with generated notes and fresh comparison evidence. No separate release PR or dispatch is needed.

See [publishing a report](Releases/README.md#publishing-a-report) for compatibility checks, version selection across multiple merges and recovery.

## License

Copyright (c) 2026 AppKitTesting contributors.

The library, tests, verification tools and documentation are licensed under the Mozilla Public License 2.0 ([MPL-2.0](LICENSE)), with one exception. The [Tags example package](Examples/Tags/Package.swift) and the code examples in this README and the [migration cookbook](Migration.md) are licensed under [MIT-0](Examples/Tags/LICENSE). You can copy and adapt those examples without attribution.

You can use the library to test a private or commercial app. If you distribute the library or a modified version, follow the [MPL distribution requirements](https://www.mozilla.org/en-US/MPL/2.0/FAQ/). [REUSE.toml](REUSE.toml) records the license for files without inline notices, including the reference fixtures.
