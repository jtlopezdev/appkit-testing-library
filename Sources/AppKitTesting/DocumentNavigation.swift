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
            let original = window.firstResponder
            guard original === window || original === text || original == nil else {
                throw Failure.focusChanged
            }
            let scroll = try documentOwner(text)
            let value = text.string
            guard text.acceptsFirstResponder else { throw Failure.focusChanged }
            try validate(text, in: scroll, value: value, responder: original)
            guard window.makeFirstResponder(text) else { throw Failure.focusChanged }
            try validate(text, in: scroll, value: value, responder: text)
        }
    }

    /// Offer one Command-Up or Command-Down to the focused view. Verify the returned
    /// viewport. A read-only view may scroll without moving its selection.
    public func navigate(_ edge: Edge, in text: NSTextView) throws -> Viewport {
        let viewport = try checked {
            let scroll = try documentOwner(text)
            let value = text.string
            let mount = try host.context()
            let key: AppKitHost.Key = edge == .beginning ? .upArrow : .downArrow
            let route = AppKitHost.Mount.KeyRoute.editing(key, .command)
            try route.requireSafeReceiver(text)
            let (event, confirmRoute) = try mount.requireLocalKeyRoute(from: text, client: nil, route: route)
            {
                let stroke = Stroke(
                    key, modifiers: .command, includeNumericPad: host.arrowKeysIncludeNumericPad)
                let event = try stroke.event(.keyDown, in: window)
                try validate(text, in: scroll, value: value, responder: text)
                return event
            }
            guard try documentOwner(text) === scroll else { throw Failure.documentChanged }
            guard window.firstResponder === text else { throw Failure.focusChanged }
            @MainActor func confirmDelivery() throws {
                try confirmRoute()
                try validate(text, in: scroll, value: value, responder: text)
            }
            try host.deliver(validating: confirmDelivery) { text.keyDown(with: event) }
            try validate(text, in: scroll, value: value, responder: text)
            let result = Viewport(
                visible: text.visibleRect, document: text.bounds, selection: text.selectedRange())
            try validate(text, in: scroll, value: value, responder: text)
            return result
        }
        guard window.firstResponder === text else { throw Failure.focusChanged }
        return viewport
    }

    private func documentOwner(_ text: NSTextView) throws -> NSScrollView {
        try requireContent(text)
        guard !text.isFieldEditor, !text.isEditable, text.isSelectable, !text.isRichText,
            let scroll = text.enclosingScrollView, scroll.documentView === text
        else { throw Failure.unsupportedDocument }
        return scroll
    }

    private func validate(
        _ text: NSTextView, in scroll: NSScrollView, value: String, responder: NSResponder?
    ) throws {
        // Reading the document can run fixture code. Check eligibility and the
        // original responder after that read, before making any focus request.
        guard text.string.utf16.elementsEqual(value.utf16), try documentOwner(text) === scroll
        else {
            throw Failure.documentChanged
        }
        try host.checkIsolation()
        guard window.firstResponder === responder else { throw Failure.focusChanged }
    }
}
