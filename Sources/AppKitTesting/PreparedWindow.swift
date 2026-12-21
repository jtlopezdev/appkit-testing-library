// SPDX-FileCopyrightText: 2026 AppKitTesting contributors
// SPDX-License-Identifier: MPL-2.0

import AppKit

/// Borrows an unpresented window. Keep callbacks local and close `host` with defer.
/// Inspect prepared controls here. Test presentation, sheet completion and activation separately.
@MainActor
public final class PreparedWindow {
    /// Failures after delivery do not imply that retrying the action is safe.
    public enum Failure: Error, Equatable {
        case outsideWindow, unsupportedDocument, focusChanged, documentChanged
        case invalidBinding, invalidEvent
        case effectMissing(handled: Bool)
    }

    public let host: AppKitHost
    let window: NSWindow

    public init(_ window: NSWindow) throws {
        host = try AppKitHost(window: window)
        self.window = window
    }

    func requireContent(_ view: NSView) throws {
        try host.checkIsolation()
        guard let root = window.contentView, view.window === window,
            view === root || view.isDescendant(of: root), !view.isHiddenOrHasHiddenAncestor
        else { throw Failure.outsideWindow }
    }

    /// Recheck isolation even when a fixture callback throws.
    func checked<T>(_ body: () throws -> T) throws -> T {
        try host.checkIsolation()
        return try host.checkedObservation(body)
    }

    /// Native configuration, independent of accessibility names and actual key routing.
    public struct Button: Equatable {
        public let title: String
        public let enabled: Bool
        public let key: String
        public let modifiers: NSEvent.ModifierFlags
        public let destructive: Bool
        public let isDefault: Bool
    }

    /// Read a native button on a prepared panel without pressing it.
    public func snapshot(of button: NSButton) throws -> Button {
        try checked {
            try requireContent(button)
            let cell = button.cell
            let state = read(button)
            guard read(button) == state, button.cell === cell else {
                throw AppKitTestError(.stale, "Button configuration changed during inspection.")
            }
            try requireContent(button)
            return state
        }
    }

    private func read(_ button: NSButton) -> Button {
        Button(
            title: button.title, enabled: button.isEnabled, key: button.keyEquivalent,
            modifiers: button.keyEquivalentModifierMask,
            destructive: button.hasDestructiveAction,
            isDefault: window.defaultButtonCell?.controlView === button)
    }

    /// Preserves NSAlert response order. Call alert.layout() before borrowing the window.
    public func buttons(in alert: NSAlert) throws -> [Button] {
        try checked {
            guard alert.window === window else { throw Failure.outsideWindow }
            let buttons = alert.buttons
            let states = try buttons.map { try snapshot(of: $0) }
            // Reading a later button can invalidate an earlier observation.
            for (button, state) in zip(buttons, states).dropLast().reversed() {
                guard try snapshot(of: button) == state else {
                    throw AppKitTestError(.stale, "Alert buttons changed during inspection.")
                }
            }
            guard alert.buttons.elementsEqual(buttons, by: { $0 === $1 }) else {
                throw Failure.outsideWindow
            }
            return states
        }
    }
}
