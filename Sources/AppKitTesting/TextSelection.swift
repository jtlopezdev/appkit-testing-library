// SPDX-FileCopyrightText: 2026 AppKitTesting contributors
// SPDX-License-Identifier: MPL-2.0

import AppKit

/// The primary selection exposed through AppKit accessibility at the time of the read.
public struct TextSelection: Equatable, Sendable {
    /// UTF-16 offsets in the element's text. A zero length indicates a caret.
    public let range: NSRange
    /// The selected text, or the empty string at a caret.
    public let text: String
}

extension Element {
    func requireSelectionAccess(to node: Node, in host: AppKitHost) throws {
        let attributes = AccessibilityAttributes(node.item)
        guard role == .textField || role == .textArea, subrole != .secureTextField,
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
    public func textSelection() throws -> TextSelection {
        try readTextSelection().selection
    }

    // A caret is an empty substring of every document. Retain the checked
    // value so selection actions can confirm which text it belongs to.
    func readTextSelection() throws -> (selection: TextSelection, value: String) {
        let (host, node) = try live()
        let focused = node.focused
        let responder = try host.context().window.firstResponder
        func checkFocus() throws {
            let window = try host.context().window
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
        // Either getter can rename a field, introduce a duplicate or
        // withdraw access. Resolve the original query after both callbacks.
        _ = try live()
        try requireAccess()
        guard range == beforeValue, range == afterValue,
            value?.utf16.elementsEqual(current.utf16) == true
        else {
            throw AppKitTestError(.stale, "The editor or its selection changed during the read.")
        }
        return (TextSelection(range: range, text: text), current)
    }
}
