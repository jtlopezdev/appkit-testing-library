# ``AppKitTesting``

Test a real AppKit view or controller in a hidden window on the main actor.

Keep the host alive until the last assertion and use `defer { host.close() }`.
A locator describes a query. An element remembers which object satisfied it.
Use the identity that matches your assertion.

| Expression | Question |
| --- | --- |
| `element.atLookup.isFocused` | Was this control focused when I found it? |
| `try element.isFocused` | Is that same control focused now? |
| `try locator.read().isFocused` | Is the unique current match focused, even if it replaced the original? |

A passing action alone cannot establish its effect. Check the UI and model after each
meaningful step. Read <doc:Guarantees> before replacing a test in a running app.

## Topics

### Hosting and lifecycle

- ``AppKitHost``
- ``AppKitHost/init(window:)``
- ``AppKitHost/contentSize``
- ``AppKitHost/resize(to:)``
- ``AppKitHost/requestContentSize(_:)``
- ``AppKitHost/checkIsolation()``
- ``AppKitHost/close()``

### Queries and identity

- ``AppKitHost/byRole(_:name:subrole:identifier:within:)``
- ``AppKitHost/button(_:)``
- ``AppKitHost/searchField(_:)``
- ``AppKitHost/staticText(_:)``
- ``AppKitHost/textArea(_:)``
- ``Locator``
- ``Element``

### Observations

- ``Element/atLookup``
- ``Element/Observation``
- ``Element/isFocused``
- ``Locator/read()``
- ``Element/textSelection``
- ``Element/tableSnapshot``
- ``Element/customActionNames``
- ``AnnouncementRecorder``
- ``AnnouncementRecorder/Snapshot``
- ``AnnouncementRecorder/snapshot(for:)``
- ``AnnouncementRecorder/requestCount``
- ``AnnouncementRecorder/requests(in:)``

### Interactions

- ``Element/press(requiringCenterHit:)``
- ``Element/performAccessibilityPress()``
- ``Element/requestAdjustment(_:)``
- ``Element/focus(requiringCenterHit:)``
- ``Element/placeCaretAtCenter(requiringStableIndex:)``
- ``Element/selectAllText()``
- ``AppKitHost/typePrintableASCII(_:)``
- ``AppKitHost/insertText(_:)``
- ``AppKitHost/pressKey(_:modifiers:)``
- ``AppKitHost/performKeyEquivalent(_:modifiers:)``
- ``Element/performKeyEquivalent(_:modifiers:)``
- ``Element/performKeyEquivalent(command:)``
- ``LocalMouseEventTarget``
- ``Element/sendMouse(_:modifiers:)``

### Geometry and text layout

- ``Element/geometry``
- ``Element/overlaps(_:)``
- ``Element/textFits``
- ``Element/textLayout``
- ``Element/TextLayout``
- ``Element/TextLayout/availableSize``
- ``Element/TextLayout/fitEstimate``
- ``Element/TextLayout/FitEstimate``
- ``Element/TextLayout/fitsWithoutClipping``
- ``Element/TextLayout/isTruncated``
- ``Element/hasTruncatedGlyphs``

### Asynchronous verification

- ``Locator/wait(timeout:until:)``
- ``Locator/wait(forCount:timeout:)``
- ``Locator/waitForRemoval(timeout:after:)``
- ``Locator/waitForTable(timeout:until:)``
- ``Locator/requireAbsence(for:maximumSampleGap:)``
- ``AppKitHost/waitUntil(_:timeout:_:)``
- ``AppKitHost/requireResponsiveness(maximumGap:_:)``

### Diagnostics

- ``AppKitTestError``
- ``AppKitTestError/Candidate``
- ``AppKitHost/failureReport(for:)``
- ``AppKitHost/debugTree()``
- ``AppKitHost/snapshot()``
- ``AccessibilitySnapshot``
- ``AppKitHost/requireCompleteTree()``
- ``AppKitHost/requireAccessibleNames(for:within:)``

### Behavioral guarantees and limitations

- <doc:Guarantees>

<!--
SPDX-FileCopyrightText: 2026 AppKitTesting contributors
SPDX-License-Identifier: MPL-2.0
-->
