// SPDX-FileCopyrightText: 2026 AppKitTesting contributors
// SPDX-License-Identifier: MPL-2.0

import AppKit

extension Element {
    /// Differences from the initial native selection seen during a synchronous operation.
    /// Equal samples cannot establish uninterrupted selection or identify its active end.
    public struct SelectionSamples: Equatable, Sendable {
        /// At least one sample had a different ordered list of native UTF-16 ranges.
        public let observedRangeChange: Bool
        /// At least one sample had a different native selection affinity.
        public let observedAffinityChange: Bool
        /// Full range and affinity samples inside the operation. Excludes
        /// endpoint checks and the separate check of a single native range.
        /// This counts observations, including duplicates, never writes.
        public let intermediateCount: Int
        /// A hint arrived while a native range or affinity getter was running.
        /// That instant went unsampled to avoid recursively calling a getter.
        /// This can happen with an unchanged selection. False cannot prove continuity.
        public let skippedGetterHint: Bool
    }

    /// Samples a focused text view or field editor before, during and after one operation.
    ///
    /// This opt-in diagnostic can catch a silent departure and return with an ordinary
    /// editor. It uses local selection notifications and key-value observation of
    /// display, layout and TextKit activity as opportunities to read native state.
    /// Processing edits in the editor's text storage can also prompt samples.
    /// In a layer-backed TextKit 1 view it also watches requests to redraw a
    /// rectangle on the original backing layer, even if the layer is already dirty.
    /// For a TextKit 1 caret in a library-owned window, a check of the window's
    /// key status can also prompt a sample. The key status is never changed.
    /// If the operation enters a nested main run loop in a common mode,
    /// run-loop phases can prompt samples. The sampler never runs the loop.
    /// Two callbacks can run in one phase with no observation between them.
    /// AppKit need not deliver these callbacks. They can coalesce or occur for
    /// unrelated reasons. Only differences in actual native samples count.
    ///
    /// The operation runs once after setup succeeds. Sampling calls back into the
    /// fixture synchronously, including its accessibility permission checks.
    /// Keep getters reentrant and free of side effects. Each endpoint must
    /// agree across two reads. The sampler can also check a single native
    /// range through the text input client. A conflicting answer or a hint
    /// during confirmation can prompt one more full sample. Inconsistent
    /// observations can throw `.stale`. Even a lasting change can escape
    /// after a getter forms its final answer, especially an affinity change.
    /// If a native sample itself enters a monitored run
    /// loop, sampling throws `.unsupported`. Operations can nest. Starting
    /// another sample of that editor from its own sample is unsupported.
    /// A change of focus, client, scope, storage, observed layer or access can throw after
    /// delivery. Never retry the operation. Sampling does not invalidate
    /// overlapping reads. Use ``textSelection`` separately to verify the accessible result.
    public func sampleSelection(during operation: () throws -> Void) throws -> SelectionSamples {
        try SelectionSampler(self).run(operation)
    }
}

@MainActor
private final class SelectionSampler {
    private let input: FocusedInput
    private let editor: NSTextView
    private var initial: Sample?
    private var backing: CALayer?
    private var storage: NSTextStorage?
    private var rangesChanged = false
    private var affinityChanged = false
    private var count = 0
    // One observer per scope, but one native read at a time per editor.
    // A nested operation can have several observers on the same storage.
    // Hold a reader only for its synchronous call on the main actor.
    private static var readers: [SelectionSampler] = []
    private var reader: SelectionSampler? { Self.readers.last { $0.editor === editor } }
    private var readingGetter = false
    private var skippedGetterHint = false
    private var hintDuringRead = false
    private var activeHint: Hint?
    private var feedback = false
    private var interrupted = false
    private var failure: (any Error)?

    init(_ element: Element) throws {
        guard !Self.readers.contains(where: { $0.input.element.item === element.item }) else {
            throw AppKitTestError(
                .unsupported, "Cannot start a selection sample inside a sample of this element.")
        }
        input = try FocusedInput(element, samplingSelection: true)
        guard let editor = input.originalTextEditor else {
            throw AppKitTestError(.unsupported, "Sampling requires a native text editor.")
        }
        self.editor = editor
        guard reader == nil else {
            throw AppKitTestError(.unsupported, "The editor is already supplying a selection sample.")
        }
        try input.checkSamplingAccess()
    }

    private enum Hint {
        case window, layout, textKit, layer, selection, editing, loop, caret
    }

    private struct Sample: Equatable {
        let ranges: [NSRange]
        let affinity: NSSelectionAffinity
    }

    private func checkAccess() throws {
        try input.checkSamplingAccess()
        if let backing, editor.layer !== backing {
            throw AppKitTestError(.stale, "The observed editor changed backing layers.")
        }
        guard editor.textStorage === storage else {
            throw AppKitTestError(.stale, "The observed editor changed text storage.")
        }
        try input.checkSamplingAccess()
        if interrupted {
            throw AppKitTestError(.unsupported, "A selection sample entered a nested main run loop.")
        }
    }

    private func native<Value>(_ getter: () -> Value) throws -> Value {
        readingGetter = true
        let value = getter()
        readingGetter = false
        try checkAccess()
        return value
    }

    private func read() throws -> Sample {
        hintDuringRead = false
        try checkAccess()
        return try Sample(
            ranges: native { editor.selectedRanges.map(\.rangeValue) },
            affinity: native { editor.selectionAffinity })
    }

    // Allow at most one additional sample for hints inside the second
    // read or the primary check. Never feed a getter its own invalidation.
    private func followUp(_ second: Sample) throws -> Sample? {
        let deferred = hintDuringRead ? try read() : nil
        let last = deferred ?? second
        // Check just a single native range through the text input client.
        // AX can have different offsets. Multiple ranges have no such check.
        guard !feedback, last.ranges.count == 1 else { return deferred }
        let primary = try native { editor.selectedRange() }
        if primary != last.ranges[0] {
            // Endpoints must agree. During delivery a difference counts
            // only if an actual range list corroborates the primary.
            if activeHint != nil, deferred == nil, !feedback {
                let later = try read()
                if later.ranges == [primary] { return later }
            }
            throw AppKitTestError(.stale, "The native selection disagreed with the text input client.")
        }
        if deferred == nil, hintDuringRead, !feedback { return try read() }
        return deferred
    }

    private func endpoint() throws -> Sample {
        Self.readers.append(self)
        defer { Self.readers.removeLast() }
        let first = try read()
        let second = try read()
        guard second == first, try (followUp(second) ?? second) == first else {
            throw AppKitTestError(.stale, "Native selection changed while checking an endpoint.")
        }
        // The getters can leave this editor intact while adding a second
        // match. Re-resolve the query before admitting work or a result.
        try input.validate()
        try checkAccess()
        return first
    }

    private func compare(_ sample: Sample, with initial: Sample) {
        if sample.ranges != initial.ranges { rangesChanged = true }
        if sample.affinity != initial.affinity { affinityChanged = true }
    }

    private func sample(_ hint: Hint) {
        if let reader {
            if reader.readingGetter {
                skippedGetterHint = true
                if reader === self {
                    hintDuringRead = true
                    if hint == activeHint { feedback = true }
                }
            }
            return
        }
        guard let initial, failure == nil else { return }
        Self.readers.append(self)
        activeHint = hint
        defer {
            Self.readers.removeLast()
            activeHint = nil
            feedback = false
        }
        do {
            compare(try read(), with: initial)
            count += 1
            // A getter can form its answer and then move the selection.
            // Keep both observations. Do not feed a getter that generated
            // the very hint that caused us to call it.
            if !feedback {
                let second = try read()
                compare(second, with: initial)
                count += 1
                if !feedback, let later = try followUp(second) {
                    compare(later, with: initial)
                    count += 1
                }
            }
        } catch {
            // Keep the first failure even if access or focus is later restored.
            failure = error
        }
    }

    func run(_ operation: () throws -> Void) throws -> Element.SelectionSamples {
        let hint: @Sendable (Hint) -> Void = { [weak self] source in
            guard Thread.isMainThread else { return }
            MainActor.assumeIsolated { self?.sample(source) }
        }
        let window = input.mount.window
        var tokens = [
            window.observe(\.viewsNeedDisplay, options: []) { _, _ in hint(.window) },
            editor.observe(\.needsLayout, options: []) { _, _ in hint(.layout) },
        ]
        defer { for observation in tokens { observation.invalidate() } }
        // Reading layoutManager instead would switch a TextKit 2 editor to compatibility mode.
        let manager = editor.textLayoutManager
        if let manager {
            tokens.append(manager.observe(\.textSelections, options: []) { _, _ in hint(.textKit) })
        }
        try input.checkSamplingAccess()
        storage = editor.textStorage
        // A backed view can invalidate glyph rectangles without changing
        // either the view's or the window's display flag.
        let redraw = manager == nil ? editor.layer.map { LayerRedraw($0) { hint(.layer) } } : nil
        backing = redraw?.layer
        defer { redraw?.stop() }
        let center = NotificationCenter.default
        let token = center.addObserver(
            forName: NSTextView.didChangeSelectionNotification, object: editor, queue: nil
        ) { _ in hint(.selection) }
        defer { center.removeObserver(token) }
        // Even a formatting-only edit can span a silent selection change.
        // Observe just this editor's storage, never a nil (wildcard) object.
        var edits: [NSObjectProtocol] = []
        if let storage {
            for name in [
                NSTextStorage.willProcessEditingNotification, NSTextStorage.didProcessEditingNotification,
            ] {
                edits.append(
                    center.addObserver(forName: name, object: storage, queue: nil) { _ in hint(.editing) })
            }
        }
        defer { for edit in edits { center.removeObserver(edit) } }
        // Tracking can spin a nested loop without sending a selection
        // notification. Observe only while the caller is doing the work.
        // An observer neither schedules work nor drives the loop.
        let phases = CFRunLoopObserverCreateWithHandler(
            nil, CFRunLoopActivity.allActivities.rawValue, true, 0
        ) { _, _ in hint(.loop) }
        // A getter can pump the loop and consume the very callback we are
        // trying to measure. A firing observer can miss its own recursion.
        // Use a separate entry observer that never calls into the editor.
        let entry = CFRunLoopObserverCreateWithHandler(
            nil, CFRunLoopActivity.entry.rawValue, true, 0
        ) { [weak self] _, _ in
            MainActor.assumeIsolated {
                if let self, self.reader === self { self.interrupted = true }
            }
        }
        guard let entry, let phases else {
            throw AppKitTestError(.unsupported, "Could not observe main run-loop phases.")
        }
        CFRunLoopAddObserver(CFRunLoopGetMain(), entry, .commonModes)
        CFRunLoopAddObserver(CFRunLoopGetMain(), phases, .commonModes)
        defer {
            CFRunLoopObserverInvalidate(phases)
            CFRunLoopObserverInvalidate(entry)
        }
        // Installing observers and obtaining the layout manager can call the
        // fixture. Resolve the original query again before authorizing work.
        try input.validate()
        let baseline = try endpoint()
        initial = baseline
        let result = Result {
            if manager == nil, baseline.ranges.count == 1, baseline.ranges.first?.length == 0 {
                try input.mount.withCaretHints({ hint(.caret) }, during: operation)
            } else {
                try operation()
            }
        }
        initial = nil
        try input.host.checkIsolation()
        if let failure { throw failure }
        compare(try endpoint(), with: baseline)
        try result.get()
        return Element.SelectionSamples(
            observedRangeChange: rangesChanged, observedAffinityChange: affinityChanged,
            intermediateCount: count, skippedGetterHint: skippedGetterHint)
    }
}

// CALayer accepts arbitrary KVC keys. This key follows the public
// setNeedsDisplayInRect: setter. There is no rectangle property to read
// and no guarantee of KVO delivery. Request neither old nor new values.
// Give each scope a distinct observer and unregister from the exact layer
// captured at installation, even if AppKit has since replaced it.
@MainActor
private final class LayerRedraw: NSObject {
    private nonisolated static let key = "needsDisplayInRect"
    let layer: CALayer
    private let source: ObjectIdentifier
    private let hint: @Sendable () -> Void

    init(_ layer: CALayer, _ hint: @escaping @Sendable () -> Void) {
        self.layer = layer
        source = ObjectIdentifier(layer)
        self.hint = hint
        super.init()
        layer.addObserver(self, forKeyPath: Self.key, options: [], context: nil)
    }

    func stop() {
        layer.removeObserver(self, forKeyPath: Self.key, context: nil)
    }

    nonisolated override func observeValue(
        forKeyPath keyPath: String?, of object: Any?, change: [NSKeyValueChangeKey: Any]?,
        context: UnsafeMutableRawPointer?
    ) {
        guard keyPath == Self.key, let layer = object as? CALayer, ObjectIdentifier(layer) == source else {
            return
        }
        hint()
    }
}
