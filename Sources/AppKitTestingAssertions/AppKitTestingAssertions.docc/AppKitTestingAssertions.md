# ``AppKitTestingAssertions``

Attach redacted AppKit diagnostics to a failing Swift Testing check.

Add both `AppKitTesting` and `AppKitTestingAssertions` to the test target. Import both
modules in your test. The core library is independent of Swift Testing and XCTest.

```swift
let status = try host.staticText("Ready")
let layout = try status.textLayout
host.expectUI("Status to fit", layout.fitsWithoutClipping, on: status, layout: layout)
```

Pass a throwing expression directly to handle a failed query inside the assertion.

```swift
host.expectUI("Find to retain focus", try host.searchField("Find").isFocused)
```

Use `expectUI` to continue checking the UI after a failure. For a prerequisite,
let `requireUI` throw so the test stops before typing into a different field.
Both helpers evaluate the condition once and attach a report only on failure.

```swift
let field = try host.searchField("Find")
try field.focus()
try host.requireUI("Find has focus", try field.isFocused, on: field)
try host.typePrintableASCII("cat")
```

The issue and attachment contain the literal expectation. Use synthetic descriptions.
The measured layout comes from the supplied snapshot. The tree describes the host
when the check failed. Geometry and roles can disclose structure. The helper leaves
ordinary Swift Testing expectations alone.

## Topics

### Reporting a failed observation

- ``AppKitTesting/AppKitHost/expectUI(_:_:on:layout:sourceLocation:)``
- ``AppKitTesting/AppKitHost/requireUI(_:_:on:layout:sourceLocation:)``

<!--
SPDX-FileCopyrightText: 2026 AppKitTesting contributors
SPDX-License-Identifier: MPL-2.0
-->
