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
        let attributes = AccessibilityAttributes(node.item)
        guard atLookup.role == .textField || atLookup.role == .textArea, atLookup.subrole != .secureTextField,
            attributes.allowsValue,
            attributes.allows(#selector(NSAccessibilityProtocol.accessibilitySelectedTextRange)),
            attributes.allows(#selector(NSAccessibilityProtocol.accessibilitySelectedText))
        else {
            throw AppKitTestError(.unsupported, "This element does not expose a readable text selection.")
        }
        try host.checkIsolation()
    }

    /// Reads AXSelectedText and AXSelectedTextRange again without changing focus.
    /// The range and selected UTF-16 units must agree with the current AX value.
    /// Restricted and secure content is unavailable, including its selection length.
    /// Rechecks the original query and focus, including a shared field editor's
    /// client. A changed element, focus, range or value can throw `.stale`.
    /// A new second match can throw `.ambiguous`. This is a sampled observation.
    /// Each access rechecks the live tree. Bind the result to reuse one reading.
    public var textSelection: TextSelection {
        get throws {
            try readTextSelection()
        }
    }

    func readTextSelection(verifying request: SelectionRequest? = nil) throws -> TextSelection {
        let (host, node) = try live()
        let focused = node.focused
        let responder = try host.context().window.firstResponder
        func checkFocus() throws {
            let window = try host.context().window
            if let request, !node.focused || window.firstResponder !== request.editor {
                throw AppKitTestError(.rejected, "The editor lost focus during selection.")
            }
            guard node.focused == focused, !focused || window.firstResponder === responder else {
                throw AppKitTestError(.stale, "Focus changed while reading the selection.")
            }
        }
        func requireAccess() throws {
            try requireSelectionAccess(to: node, in: host)
            try checkFocus()
        }
        try requireAccess()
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
        return TextSelection(range: range, text: text)
    }
}
