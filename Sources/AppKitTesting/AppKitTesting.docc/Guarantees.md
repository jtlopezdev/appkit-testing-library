# Decide what a component test establishes

Choose an observation that distinguishes a working component from the defect you want to catch.

## Choose the absence claim

Use ``Locator/atMostOne()`` for an immediate optional match or ``Locator/wait(forCount:timeout:)`` with zero for the first empty result. Both allow an unhidden root exposing no nodes. To prove a transition, ``Locator/waitForRemoval(timeout:after:)`` requires one initial match and can remove the last control.

``Locator/requireAbsence(for:maximumSampleGap:)`` requires an exposed node at every sample, even for a zero duration. An empty exposed group qualifies. Otherwise, losing the entire UI could satisfy a check intended to watch a live component. None of these operations can establish absence with a hidden root or opaque children in scope.

## Inspect a dismissed panel

In an application test, check the selected record before dismissal. Exercise the real shortcut and check the destination, first responder and controller state before cleanup. Once the app has hidden the panel, borrow it using ``AppKitHost/init(window:)``. Compare native and accessible counts and selections in one ``Element/tableSnapshot``. Close the host before reopening. Borrowing cannot detect presentation between checks.

## Keep the intended size contract

- For an imposed frame below a minimum, keep a detached AppKit test. Set the frame, run layout and check the resulting size before inspecting the children.
- For window constraints, check ``AppKitHost/contentSize`` after mounting. Use ``AppKitHost/requestContentSize(_:)`` to observe the negotiated result. Test points below, at and above a boundary. Use ``AppKitHost/resize(to:)`` for an exact result. A rejection can leave the new size in place.
- Keep a visible test for a window edge drag, live resizing, screen limits and key-window behavior.

## Separate layout from rendering

Read ``Element/textLayout`` once. Inspect ``Element/TextLayout/fitEstimate`` to distinguish a line limit from a size limit. Compare the required size with ``Element/TextLayout/availableSize`` in label points. A scaled label can have a different frame width in host coordinates.

Even a fitting label can be clipped by its ancestors. A sibling can cover a label whose ``Element/TextLayout/fitsWithoutClipping`` is true. A transparent label can also pass. Check the native label’s `alphaValue` separately. Use ``Element/overlaps(_:)`` to check two clipped rectangles. On overflow, ``Element/TextLayout/isTruncated`` is nil. Keep a rendering test for paint order, ellipses and contrast.

## Verify an interaction once

A local target, responder or field editor may accept an input without updating the right record. Check the callback count and model as well as the next UI state. A throwing interaction can already have produced an effect. Never retry automatically. Keep application tests for menu routing, real pointer tracking, gestures, system input and sheets.

After an asynchronous update, wait for the producer's completion before checking for extra callbacks. A value already present before completion cannot prove the update ran. Preserve the original element to check focus and UTF-16 selection, then check the next edit. A new locator read can match a replacement. A sampled absence can miss changes between reads.

Use ``AnnouncementRecorder/snapshot(for:)`` to check the destination before dismissal. Check the ordered requests and require zero requests elsewhere. For a hidden host, compare ``AnnouncementRecorder/requestCount`` with the expected total and ``AnnouncementRecorder/messages(in:)`` with the expected messages in the intended window. This measures requests at the callback boundary. Check VoiceOver delivery separately.

## Collect diagnostics before closing

Use ``AppKitHost/failureReport(for:)`` with synthetic fixtures. The report omits names and values but can disclose structure. For Swift Testing, add the optional `AppKitTestingAssertions` product to your test target, import it and call `host.expectUI` for a nonfatal check or `try host.requireUI` for a prerequisite before typing. Only a false or throwing condition attaches a report. Supply the measured `layout:` to include its sizes even if the target later changes. Ordinary assertions and debug trees may print fixture data.

<!--
SPDX-FileCopyrightText: 2026 AppKitTesting contributors
SPDX-License-Identifier: MPL-2.0
-->
