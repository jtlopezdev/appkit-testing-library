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

For a badge or selection fill, use ``Element/sampleDrawing(at:radius:)`` on a synthetic fixture. Request a flat area away from text and edges. Check the opacity and color range of every returned pixel before and after the change. This redraws the content hierarchy, including siblings that can intercept painting while passing hits through. The result can look correct even when the original code forgot to schedule a redraw. Keep a visible test for display updates, effects and contrast.

If the view has a stable name and its own backing layer, establish the initial drawing. Then wrap a single synchronous action in ``AppKitHost/observeLayerInvalidation(of:during:)``. It requires clean layers and reads each pending update before another layout traversal. Check the returned flags in input order. A redraw during the action can consume the request. An unrelated update can also mark a layer. Verify the new color separately.

## Keep the original recipient

Use ``Element/typePrintableASCII(_:)`` after dismissing a search field or switching panes. Keep a handle to the original destination and let the application restore focus. A change of field editor client can stop delivery between key-down and key-up. Owned windows also observe changes through makeFirstResponder. Borrowed windows check at event boundaries. A handler can forward input elsewhere while keeping focus. Check the outcome at both destinations. Use ``AppKitHost/typePrintableASCII(_:)`` when following focus is intentional.

## Hold a reply across an edit

Inject ``ReplyQueue/capture(_:reply:)`` where a fixture requests data. Send the second response first with ``ReplyQueue/respond(to:with:)``. Check the component’s writes after each reply, including writes that later disappear. Only pending indices are available. A failed attempt consumes the supplied index. Closing the host or observed window releases pending callbacks. Provide independent teardown for any suspended worker.

When a reply triggers a synchronous second reply, ``ReplyQueue/activeIndices`` lists the active callbacks from outermost to innermost. The two indices appear in opposite order in ``ReplyQueue/deliveryOrder`` and ``ReplyQueue/returnOrder``. A return is recorded even if the isolation check after delivery fails. Observe a worker's actual completion separately.

Use ``Element/watchFocus(tracking:)`` to bind a check to the current recipient and optionally a document. Track the current document with a side-effect-free closure and check it by identity. Call ``FocusWatch/sample()`` at document and borrowed window responder changes. An unsampled switch and return can be invisible. Use ``FocusWatch/verify()`` after the producer finishes. The watch observes delivery without filtering stale responses.

Use ``FocusWatch/read(_:)`` for a single synchronous value snapshot. It skips the closure if the initial verification fails. After the closure returns or throws, a failed verification takes precedence over the answer or error. A getter can already have exposed its value to another observer. The same recipient and document can also serve a newer request. Check the request identity, revision and effects independently.

## Choose where to offer a shortcut

To require interception, assert the Boolean returned by ``Element/performFocusedWindowKeyEquivalent(command:)`` and the intended effect. A handler can increment a counter and still decline. A rejection from a refusal check alone cannot distinguish those outcomes.

For a shortcut intended for a menu, start a separate fixture with the expected element focused. Use ``Element/verifyWindowDeclines(command:unchanged:)`` to catch a window consuming the event or changing state on refusal. Supply an independent effect check. A refusal does not establish what an installed menu would do.

Use ``Element/performKeyEquivalent(command:)`` to exercise the button's own binding. To catch interception by other views, use ``Element/performWindowKeyEquivalent(command:)`` on a fresh fixture. For Command-arrows in a focused editor, use ``AppKitHost/performWindowKeyEquivalent(commandArrow:extendingSelection:)`` and check the selection, interceptor count and next edit. A refusal ends the offer. A window can consume the event without reaching the intended handler.

For a fixture-owned detached menu, ``PreparedWindow/verify(_:in:item:target:effect:)`` starts at its root. Omitting the root starts at the item's menu. Both require a unique binding across the tree and one pair of AppKit action notifications with the same item, literal key, modifier mask, target and selector. Assert the intended receiver's own action count and effect. The application still decides which window and menu receive a real event.

For Shift-Command-S, spell the item's key as `"S"` and supply `.init("S", keyCode: 1, modifiers: [.command, .shift])` for a US layout. An uppercase shortcut requires Shift. A lowercase item with explicit Shift can match a plain Command-S in a detached menu. The verifier treats it as competition for the plain shortcut. It never changes the item or retries a refusal.

## Verify an interaction once

A local target, responder or field editor may accept an input without updating the right record. Check the callback count and model as well as the next UI state. A throwing interaction can already have produced an effect. Never retry automatically. Keep application tests for menu routing, real pointer tracking, gestures, system input and sheets.

After an asynchronous update, wait for the producer's completion before checking for extra callbacks. A value already present before completion cannot prove the update ran. Preserve the original element to check focus and UTF-16 selection, then check the next edit. A new locator read can match a replacement. A sampled absence can miss changes between reads.

Bind one ``Element/textSelection`` when checking a range and its text. Equality requires the same accessible range, exact UTF-16 units and observed native affinity. Without a text view or focused field editor, ``Element/TextSelection/nativeAffinity`` is nil. Affinity alone cannot tell you which end will move with Shift–Right. Check the movement and resulting edit. Center placement requests and verifies downstream affinity. For a text view or focused field editor the read also samples native ranges and listens for that editor's selection notification. A notified change and return can invalidate the read. A silent excursion between samples can be missed. Compare native offsets separately when a wrapped terminal omits physical row separators from its accessible text. To detect an older callback overwriting a newer choice, record the selection during the callback and after it returns.

For an ordinary focused editor, ``Element/sampleSelection(during:)`` compares native ranges and affinity across one synchronous operation. A positive observation can reveal an intermediate selection that returned before a getter finished. Layout, drawing, key status checks in an owned window and TextKit activity can prompt extra samples. These include requests to redraw a rectangle on the original TextKit 1 backing layer. Replacing that layer can make the result stale.

The sampler watches the original editor's text storage as it processes edits. A formatting edit can expose an intermediate change even in a single callback. An edit processed only after the selection returns can miss it. Replacing the storage or getting two different native answers at an endpoint can throw `.stale`. The two endpoint checks are excluded from `intermediateCount`.

A hint usually prompts two intermediate reads. The sampler keeps both results and avoids a second read if the first getter generates the same hint. A hint during confirmation can prompt one additional read after the getter returns. Check ``Element/SelectionSamples/skippedGetterHint`` separately. The sampler skipped the instant of the callback, even if it sampled again later. This can happen with an unchanged selection.

For a single native range the sampler can also ask the text input client for its selection. This check is excluded from `intermediateCount`. A contradiction at an endpoint throws `.stale`. During the operation the sampler can use the extra read to check a conflicting answer against the full native list. An unresolved disagreement throws `.stale`. The primary range cannot confirm secondary ranges or affinity. A change can still escape after the final answer forms, even if it persists. Keep getters free of side effects.

If the operation enters a nested main run loop in a common mode, the sampler also listens for phase changes. It never advances the loop. Multiple callbacks can run between samples. Sampling calls fixture getters reentrantly. If a native sample itself enters a monitored loop, the sampler throws `.unsupported` because a getter could have consumed queued work. Sampling operations can nest, but starting another observation of the same editor inside a native sample is unsupported. Delivery may already have occurred. Never retry the operation.

AppKit can skip callbacks, especially for caret moves, affinity changes and pending layout. A getter can change state after forming its last answer. The operation can still run on a changed starting selection. Even a persistent change can escape the final read. Equal samples cannot prove the selection held, and a difference cannot establish its cause. The observation does not invalidate independent reads. Verify the accessible result and the next edit separately.

If you control a writer, call ``Element/TextSelection/reportChange(in:)`` synchronously for the actual text view or field editor. A report invalidates overlapping reads for that editor, including nested reads and the final confirmation of Select All or center placement. The operation may already have taken effect. Fresh reads start independently. The library sends no selection notification to your app.

Compare all installed native ranges and affinity before and after the setter to detect movement. This excludes a refused request. An equal reinstallation can still reset the active end. If the test requires an uninterrupted keyboard selection, report even those confirmed writes and verify the next edit. Changes confined to an unobserved setter or completed before observation can escape detection.

Use ``AnnouncementRecorder/snapshot(for:)`` to check the destination before dismissal. Check the ordered requests and require zero requests elsewhere. For a hidden host, compare ``AnnouncementRecorder/requestCount`` with the expected total and ``AnnouncementRecorder/messages(in:)`` with the expected messages in the intended window. This measures requests at the callback boundary. Check VoiceOver delivery separately.

## Collect diagnostics before closing

Use ``AppKitHost/failureReport(for:)`` with synthetic fixtures. The report omits names and values but can disclose structure. For Swift Testing, add the optional `AppKitTestingAssertions` product to your test target, import it and call `host.expectUI` for a nonfatal check or `try host.requireUI` for a prerequisite before typing. Only a false or throwing condition attaches a report. Supply the measured `layout:` to include its sizes even if the target later changes. Ordinary assertions and debug trees may print fixture data.

<!--
SPDX-FileCopyrightText: 2026 AppKitTesting contributors
SPDX-License-Identifier: MPL-2.0
-->
