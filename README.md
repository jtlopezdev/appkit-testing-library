# AppKitTesting

Test a real AppKit view in a hidden window with `swift test`. Find controls by accessible name, send keys to the actual first responder, and check what changed. No app launch, desktop input, VM, or Accessibility permission is needed for the library's local path.

This is a working name for an experimental macOS package. It uses AppKit and a Mac windowing session. Native controls, delegates, formatters and actions still run.

## A first test

This [test](Examples/Tags/Tests/TagsTests/TagEditorTests.swift) exercises the [tag editor](Examples/Tags/Sources/Tags/TagEditor.swift) from a separate Swift package.

```swift
import AppKitTesting
import Tags
import Testing

@Test @MainActor
func addingATagUpdatesTheConfirmation() throws {
    let host = try AppKitHost(TagEditor())
    defer { host.close() }

    try host.getByRole(.textField, name: "Tag").focus()
    try host.typeText("swift")
    try host.getByRole(.button, name: "Add tag").press(requiringCenterHit: true)

    let confirmation = try host.getByRole(.staticText, name: "Added swift")
    #expect(confirmation.value == "Added swift")
    #expect(try host.getByRole(.textField, name: "Tag").value == "")
}
```

Run `make examples` to try it alongside the [XCTest version](Examples/Tags/Tests/TagsTests/TagEditorXCTests.swift). Only the example's test target links this package.

## Use it in a local project

Use Swift 6.2 or newer on macOS. The deployment target is macOS 15. Give your tests access to the actual AppKit component, for example through a library target. The [example manifest](Examples/Tags/Package.swift) shows a complete setup. With sibling checkouts, add this dependency to your package.

```swift
.package(name: "AppKitTesting", path: "../appkit-testing")
```

Add the product to your **test target** dependencies.

```swift
.product(name: "AppKitTesting", package: "AppKitTesting")
```

Run on the main actor. Use `try AppKitHost(view)` or `try AppKitHost(controller)` for a detached fixture. Pass `size:` to override the default 640 × 480 point canvas. Use `try AppKitHost(window: existingWindow)` to exercise an already constructed, hidden window. Keep its own controller alive. `close()` detaches an owned fixture and leaves borrowed windows intact.

The library cannot sandbox your code. A callback can still open another window or perform real I/O. Use controlled collaborators and keep the component's production wiring intact.

## Find a control

Start with the role and accessible name a person would use. All queries accept `name:`, `subrole:`, `identifier:` and `within:`. Omitted filters match anything. String comparisons are exact and case-sensitive. An identifier can narrow a search, but it never supplies a missing accessible name.

| Query | No matches | One match | Multiple matches |
| --- | --- | --- | --- |
| `getByRole` | Throws | Element | Throws |
| `queryByRole` | `nil` | Element | Throws |
| `getAllByRole` | Throws | Array | Array |
| `queryAllByRole` | Empty array | Array | Array |
| `findByRole` | Waits up to a deadline | Element | Throws immediately |

```swift
let footer = try host.getByRole(.group, name: "Footer")
let save = try host.getByRole(.button, name: "Save", within: footer)
try save.press()
_ = try await host.findByRole(.staticText, name: "Saved", timeout: .seconds(2))
```

- The search starts at the content view. Accessible cells, virtual children, and descendants of ignored containers participate. Window chrome and hidden view branches are outside the scope. `within:` searches a match's descendants.
- Names use the view's accessibility label, the accessible object's label, its title, its linked title element, then the value for static text. Editable contents and placeholders never act as name fallbacks.
- Search and secure fields share `.textField`. Use `subrole: .searchField` or `subrole: .secureTextField`. A field with no subrole filter also matches those variants. Some search accessories are opaque to public in-process APIs. They are excluded from global counts, annotated in snapshots, and an attempt to query inside an incomplete search field throws.
- Element properties capture the last query. Query again to see a changed value. Actions recheck identity, name, role, scope, and enabled state. A removed, renamed or newly ambiguous singular target fails before activation. A scoped match also fails if it moves outside the selected group.
- `findByRole` and `waitUntil` yield the main actor, default to a one-second timeout, and honor task cancellation. Errors from a predicate propagate immediately. Use a read-only predicate.

```swift
try await host.waitUntil("Send becomes enabled") {
    try host.getByRole(.button, name: "Send").isEnabled
}
```

## Interact and inspect the result

| Operation | What it exercises | Boundary |
| --- | --- | --- |
| `element.press()` | A native button, checkbox or radio button's `performClick`, or one virtual button AX press | No pointer tracking. Buttons with an action need an explicit target. |
| `element.press(requiringCenterHit: true)` | Also checks the content hierarchy and native cell's tracking area at the midpoint | Local geometry only. A covered or clipped center can fail. |
| `element.focus()` and `hasFocus()` | Actual window first responder or the field's current editor | A hidden window does not become the system key window. |
| `host.typeText("aaB!")` | Local key-down and key-up events for printable US ASCII | Sends to the current responder. Unsupported input fails before the first character. |
| `host.pressKey(.tab)` | Tab, Shift-Tab, Delete, Escape or Return through the responder | No application event loop, window event interception or global shortcuts. |

Focus is checked again before key-up. If key-down transfers focus, the new in-scope responder receives key-up. If editing returns focus to the window itself there is no content responder for key-up.

Use `.value` for a string or numeric value expressed as text. Secure contents are omitted. A stock `NSTextView` can be editable while reporting `isEnabled == false` through AppKit accessibility. Check `isEditable` and the observed edit. A successful press alone cannot prove the action had the desired effect.

New windows without an initial responder ask AppKit to calculate their key-view loop after layout. Use a borrowed window for application-managed key order. An owned window refuses presentation and remembers the attempt. `try host.checkIsolation()` verifies attachment and window state. This guard covers the hosted window only.

## Diagnose a failure

Print `try host.debugTree()` or encode `try host.snapshot()` with `JSONEncoder`. Both omit editable values. Labels, identifiers, and static text are visible, so use synthetic fixture data. Catch `AppKitTestError` and inspect `reason` when asserting a specific failure.

```text
Found 2 matches for AXButton named "Save". Use within or an identifier.
AXGroup "Toolbar" [disabled]
  AXButton "Save" id="Toolbar"
AXGroup "Footer" [disabled]
  AXButton "Save" id="Footer"
```

## Decide which tests to keep visible

Use a quiet test for the behavior your component owns. Check the visible state and the value sent to the model. A correct confirmation can hide an uncleared field or a change to the wrong record.

Use XCUITest for application launch, key windows, menus, shortcuts, sheets, real clicks and gestures, input methods and rendering. Verify keyboard navigation and VoiceOver in the running app.

## Run the package tests

From this checkout, run `make examples` to try the consumer tests or `make check` for the full quiet suite.

See the [verification guide](Verification/README.md) for the tested configurations and limitations. Only run `make compare` with permission to use an exclusive, unlocked Mac session. It launches a visible app and uses the pointer and keyboard.

[MIT license](LICENSE).
