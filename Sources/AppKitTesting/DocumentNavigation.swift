// SPDX-FileCopyrightText: 2026 AppKitTesting contributors
// SPDX-License-Identifier: MPL-2.0

import AppKit

extension PreparedWindow {
    public enum Edge { case beginning, end }

    /// Viewport and document use the text view's coordinate system. Selection uses UTF-16.
    public struct Viewport: Equatable {
        public let visible: NSRect
        public let document: NSRect
        public let selection: NSRange
    }

    /// Opt in to selecting a plain, noneditable scroll document. Never resign a field editor.
    public func focusForReading(_ text: NSTextView) throws {
        try checked {
            let scroll = try documentOwner(text)
            let value = text.string
            guard text.acceptsFirstResponder,
                window.firstResponder === window
                    || window.firstResponder === text || window.firstResponder == nil
            else { throw Failure.focusChanged }
            guard try documentOwner(text) === scroll, text.string.utf16.elementsEqual(value.utf16)
            else { throw Failure.documentChanged }
            try host.checkIsolation()
            guard window.makeFirstResponder(text) else { throw Failure.focusChanged }
            try validate(text, in: scroll, value: value)
        }
    }

    /// Offer one Command-Up or Command-Down to the focused view. Verify the returned
    /// viewport. A read-only view may scroll without moving its selection.
    public func navigate(_ edge: Edge, in text: NSTextView) throws -> Viewport {
        try checked {
            let scroll = try documentOwner(text)
            let value = text.string
            let event = try navigationEvent(edge)
            try validate(text, in: scroll, value: value)
            text.keyDown(with: event)
            try validate(text, in: scroll, value: value)
            let result = Viewport(
                visible: text.visibleRect, document: text.bounds, selection: text.selectedRange())
            try validate(text, in: scroll, value: value)
            return result
        }
    }

    private func navigationEvent(_ edge: Edge) throws -> NSEvent {
        let up = edge == .beginning
        let arrow: NSEvent.SpecialKey = up ? .upArrow : .downArrow
        let key = String(arrow.unicodeScalar)
        var flags: NSEvent.ModifierFlags = [.command, .function]
        if host.arrowKeysIncludeNumericPad { flags.insert(.numericPad) }
        guard window.windowNumber > 0,
            let event = NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0,
                windowNumber: window.windowNumber, context: nil, characters: key,
                charactersIgnoringModifiers: key, isARepeat: false, keyCode: up ? 126 : 125)
        else { throw Failure.invalidEvent }
        return event
    }

    private func documentOwner(_ text: NSTextView) throws -> NSScrollView {
        try requireContent(text)
        guard !text.isFieldEditor, !text.isEditable, text.isSelectable, !text.isRichText,
            let scroll = text.enclosingScrollView, scroll.documentView === text
        else { throw Failure.unsupportedDocument }
        return scroll
    }

    private func validate(_ text: NSTextView, in scroll: NSScrollView, value: String) throws {
        guard try documentOwner(text) === scroll, text.string.utf16.elementsEqual(value.utf16)
        else {
            throw Failure.documentChanged
        }
        guard window.firstResponder === text else { throw Failure.focusChanged }
        try host.checkIsolation()
    }
}
