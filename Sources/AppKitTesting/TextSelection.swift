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
    /// Reads AXSelectedText and AXSelectedTextRange again without changing focus.
    /// The range and selected UTF-16 units must agree with the current AX value.
    /// Restricted and secure content is unavailable, including its selection length.
    public func textSelection() throws -> TextSelection {
        let (host, node) = try live()
        guard role == .textField || role == .textArea, subrole != .secureTextField,
            !(node.view is NSSecureTextField), (node.view as? NSTextView)?.isFieldEditor != true,
            Node.permits(#selector(NSAccessibilityProtocol.accessibilityValue), on: item),
            Node.permits(#selector(NSAccessibilityProtocol.accessibilitySelectedTextRange), on: item),
            Node.permits(#selector(NSAccessibilityProtocol.accessibilitySelectedText), on: item)
        else {
            throw AppKitTestError(.unsupported, "This element does not expose a readable text selection.")
        }
        let range = item.accessibilitySelectedTextRange()
        try host.checkIsolation()
        let current = node.value
        try host.checkIsolation()
        guard range.location != NSNotFound, range.location >= 0,
            range.length >= 0, let current, range.length <= current.utf16.count - range.location
        else {
            throw AppKitTestError(.unsupported, "AppKit did not report a valid selection range.")
        }
        let text = item.accessibilitySelectedText()
        try host.checkIsolation()
        guard let text, text.utf16.count == range.length,
            current.utf16.dropFirst(range.location).prefix(range.length).elementsEqual(text.utf16)
        else {
            throw AppKitTestError(.unsupported, "AppKit did not report text matching the selection range.")
        }
        return TextSelection(range: range, text: text)
    }
}
