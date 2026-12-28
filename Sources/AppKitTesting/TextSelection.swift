// SPDX-FileCopyrightText: 2026 AppKitTesting contributors
// SPDX-License-Identifier: MPL-2.0

import AppKit

extension Element {
    /// The primary selection exposed through AppKit accessibility at the time of the read.
    public struct TextSelection: Equatable, Sendable {
        /// UTF-16 offsets in the element's text. A zero length indicates a caret.
        public let range: NSRange
        /// The selected text, or the empty string at a caret.
        public let text: String
        /// The text view's selection affinity, if the element is a native
        /// text view or has a focused field editor. This can distinguish
        /// the two sides of a line wrap. It does not identify the anchor
        /// of a Shift selection. Check the next movement separately.
        public let nativeAffinity: NSSelectionAffinity?

        /// Compares the accessible range, exact UTF-16 units and observed affinity.
        public static func == (lhs: Self, rhs: Self) -> Bool {
            lhs.range == rhs.range && lhs.nativeAffinity == rhs.nativeAffinity
                && lhs.text.utf16.elementsEqual(rhs.text.utf16)
        }

        /// Invalidates selection reads in progress for this exact editor.
        ///
        /// In a test fixture, call synchronously when the installed native ranges
        /// or affinity change. For example, compare both before and after calling
        /// `super.setSelectedRanges(_:affinity:stillSelecting:)`. An attempted
        /// write can be refused or leave the selection unchanged.
        ///
        /// Covers reported changes even if the selection returns before AppKit
        /// sends a notification. No effect on future reads. This neither reads
        /// the editor nor sends a selection notification to the application.
        @MainActor
        public static func reportChange(in editor: NSTextView) {
            reports.post(name: .init("selectionChanged"), object: editor)
        }

        @MainActor fileprivate static let reports = NotificationCenter()
    }
}

@MainActor
struct SelectionRequest {
    let editor: NSTextView
    let range: NSRange
    let text: String

    // A collapsed caret can be part of marked text. The next commit can
    // then replace several characters even when both ranges agree.
    func checkEditor() throws {
        guard !editor.hasMarkedText(), editor.selectedRanges.count == 1,
            editor.selectedRange() == range, editor.string.utf16.elementsEqual(text.utf16)
        else { throw AppKitTestError(.rejected, "The editor did not retain the requested text selection.") }
    }
}

extension Element {
    func requireSelectionAccess(to node: Node, in host: AppKitHost) throws {
        try requireSelectionPermissions(on: node)
        try host.checkIsolation()
        // A borrowed window getter can withdraw access during isolation.
        // Never rely on the earlier grant to read even a native range.
        try requireSelectionPermissions(on: node)
        try host.requireOpen()
    }

    func requireSelectionPermissions(on node: Node? = nil) throws {
        let attributes = AccessibilityAttributes(node?.item ?? item)
        guard atLookup.role == .textField || atLookup.role == .textArea, atLookup.subrole != .secureTextField,
            attributes.allowsValue,
            attributes.allows(#selector(NSAccessibilityProtocol.accessibilitySelectedTextRange)),
            attributes.allows(#selector(NSAccessibilityProtocol.accessibilitySelectedText))
        else {
            throw AppKitTestError(.unsupported, "This element does not expose a readable text selection.")
        }
    }

    /// Reads AXSelectedText and AXSelectedTextRange again without changing focus.
    /// The range and selected UTF-16 units must agree with the current AX value.
    /// Restricted and secure content is unavailable, including its selection length.
    /// Rechecks the original query and focus, including a shared field editor's
    /// client. A changed element, focus, range or value can throw `.stale`.
    /// Checks the native text view or focused field editor for changed ranges, affinity
    /// and selection notifications. A notification invalidates a read even
    /// if the range returns. For additional evidence in a focused editor,
    /// see ``sampleSelection(during:)``. For silent changes between samples, a fixture
    /// can call ``TextSelection/reportChange(in:)``. Unreported changes can be
    /// missed. Native and AX offsets can legitimately differ.
    /// A new second match can throw `.ambiguous`. This is a sampled observation.
    /// Each access rechecks the live tree. Bind the result to reuse one reading.
    public var textSelection: TextSelection {
        get throws {
            try readTextSelection()
        }
    }

    func readTextSelection(verifying request: SelectionRequest? = nil) throws -> TextSelection {
        // Even the initial label lookup can change a delivered selection
        // and put it back. A field's responder is only a candidate until
        // the live query confirms the client. Never read a range here.
        var candidate = request?.editor ?? (item as? NSTextView)
        if candidate == nil, atLookup.role == .textField, atLookup.subrole != .secureTextField {
            candidate = try host?.context().window.firstResponder as? NSTextView
        }
        var notified = false
        let changed: @MainActor @Sendable () -> Void = { notified = true }
        func observe(_ view: NSTextView) -> () -> Void {
            let receive: @Sendable (Notification) -> Void = { _ in MainActor.assumeIsolated { changed() } }
            let center = NotificationCenter.default
            let native = center.addObserver(
                forName: NSTextView.didChangeSelectionNotification, object: view, queue: nil, using: receive)
            let reports = TextSelection.reports
            let local = reports.addObserver(forName: nil, object: view, queue: nil, using: receive)
            return {
                center.removeObserver(native)
                reports.removeObserver(local)
            }
        }
        var stop = candidate.map(observe)
        defer { stop?() }
        let (host, node) = try live()
        let focused = node.focused
        let window = try host.context().window
        let responder = window.firstResponder
        let editor = (node.view as? NSTextView) ?? (focused ? responder as? NSTextView : nil)
        if candidate !== editor {
            stop?()
            notified = false
            stop = editor.map(observe)
        }
        func confirmRecipient() throws {
            if let request, !node.focused || window.firstResponder !== request.editor {
                throw AppKitTestError(.rejected, "The editor lost focus during selection.")
            }
            guard node.focused == focused, !focused || window.firstResponder === responder else {
                throw AppKitTestError(.stale, "Focus changed while reading the selection.")
            }
            try host.requireOpen()
        }
        func checkFocus() throws {
            try host.checkIsolation()
            try confirmRecipient()
        }
        func requireAccess() throws {
            try requireSelectionAccess(to: node, in: host)
            try confirmRecipient()
        }
        try requireAccess()
        // During tracking, AppKit can defer notification until mouse-up.
        // Compare each coordinate system only with its own earlier sample.
        func affinity() throws -> NSSelectionAffinity? {
            guard let editor else { return nil }
            try requireAccess()
            let value = editor.selectionAffinity
            try requireAccess()
            return value
        }
        let native = editor?.selectedRanges
        let initialAffinity = try affinity()
        let range = item.accessibilitySelectedTextRange()
        try checkFocus()
        let current = try node.readValue()
        try checkFocus()
        guard range.location != NSNotFound, range.location >= 0,
            range.length >= 0, let current, range.length <= current.utf16.count - range.location
        else {
            throw AppKitTestError(.unsupported, "AppKit did not report a valid selection range.")
        }
        // A cell or its owner can revoke access while reporting the range.
        try requireAccess()
        let text = item.accessibilitySelectedText()
        try checkFocus()
        guard let text, text.utf16.count == range.length,
            current.utf16.dropFirst(range.location).prefix(range.length).elementsEqual(text.utf16)
        else {
            throw AppKitTestError(.unsupported, "AppKit did not report text matching the selection range.")
        }
        // Equal substrings can occur at different UTF-16 offsets. Check the
        // original scope and the complete value even when the text matches.
        let (_, confirmed) = try live()
        try requireAccess()
        let beforeValue = item.accessibilitySelectedTextRange()
        try checkFocus()
        let value = try confirmed.readValue()
        try checkFocus()
        try requireAccess()
        let afterValue = item.accessibilitySelectedTextRange()
        try checkFocus()
        // Confirm a requested native selection on both sides of the last
        // lookup. Reading the editor can change the scope, and resolving
        // the original query can move the selection or withdraw access.
        if let request {
            try requireAccess()
            try request.checkEditor()
        }
        let confirmedAffinity = try affinity()
        let sameNativeRanges = editor?.selectedRanges == native
        _ = try live()
        try requireAccess()
        guard range == beforeValue, range == afterValue,
            value?.utf16.elementsEqual(current.utf16) == true
        else {
            throw AppKitTestError(.stale, "The editor or its selection changed during the read.")
        }
        if let request {
            // A caret is an empty substring of every document.
            guard range == request.range, current.utf16.elementsEqual(request.text.utf16) else {
                throw AppKitTestError(.rejected, "AppKit reported a different selection or value.")
            }
            try request.checkEditor()
            try checkFocus()
        }
        // Resolving the last query can itself move a tracking selection
        // silently, including between two sides of the same insertion point.
        let finalAffinity = try affinity()
        let finalRanges = editor?.selectedRanges
        try requireAccess()
        guard sameNativeRanges, native == finalRanges, initialAffinity == confirmedAffinity,
            finalAffinity == initialAffinity, !notified
        else {
            throw AppKitTestError(
                request == nil ? .stale : .rejected, "The editor selection changed during the read."
            )
        }
        return TextSelection(range: range, text: text, nativeAffinity: initialAffinity)
    }
}
