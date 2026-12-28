// SPDX-FileCopyrightText: 2026 AppKitTesting contributors
// SPDX-License-Identifier: MPL-2.0

import AppKit

extension AppKitHost {
    /// Offer a Command-arrow once to the hidden window while a text editor
    /// has focus. A different view can intercept it. A false answer does
    /// not send keyDown to the editor or offer the event to a menu.
    /// Use only when the fixture owns all handlers. Verify the destination
    /// and any changes independently, even on refusal.
    public func performWindowKeyEquivalent(commandArrow key: Key, extendingSelection: Bool = false)
        throws -> Bool
    {
        remember("performWindowKeyEquivalent")
        let mount = try context()
        let shortcut = try PreparedWindow.Shortcut(commandArrow: key, extendingSelection: extendingSelection)
        let (_, event, confirm) = try mount.prepareInput(for: .editing(key, shortcut.modifiers)) {
            let event = try shortcut.event(in: mount.window, numericPad: arrowKeysIncludeNumericPad)
            try shortcut.requireButton(nil, in: mount.root)
            return event
        }
        func confirmDelivery() throws {
            try shortcut.requireButton(nil, in: mount.root)
            try confirm()
        }
        return try deliver(validating: confirmDelivery) { mount.window.performKeyEquivalent(with: event) }
    }
}

extension Element {
    /// Offer one US Command letter to the focused element's hidden window.
    /// Returns the actual window answer. A declining handler can still act.
    /// Verify the destination and effect separately. The same restrictions
    /// as verifyWindowDeclines apply. There is no fallback or menu dispatch.
    public func performFocusedWindowKeyEquivalent(command character: Character) throws -> Bool {
        host?.remember("performFocusedWindowKeyEquivalent")
        return try offerFocusedCommand(character) { true }
    }

    /// Offer a US Command letter once to this focused element's window.
    /// Require refusal, stable focus and the caller's unchanged-state check.
    /// Use fixture-local handlers and a fresh fixture for a separate menu
    /// test. No event goes to the application, a menu or a fallback handler
    /// from this method. A window override can act even if it returns false.
    /// Excludes clipboard shortcuts, matching content buttons and the same
    /// tracking controls as the window arrow probe.
    public func verifyWindowDeclines(command character: Character, unchanged: () throws -> Bool) throws {
        host?.remember("verifyWindowDeclines")
        if try offerFocusedCommand(character, onRefusal: unchanged) {
            throw AppKitTestError(.rejected, "The window handled the shortcut. Check for interception.")
        }
    }

    private func offerFocusedCommand(_ character: Character, onRefusal: () throws -> Bool) throws -> Bool {
        let stroke = try Stroke(character: character, command: true)
        guard character.isLetter, !["c", "v", "x"].contains(stroke.characters) else {
            throw AppKitTestError(.unsupported, "Use a US Command letter other than Copy, Paste or Cut.")
        }
        let shortcut = PreparedWindow.Shortcut(
            String(character), keyCode: stroke.code, modifiers: stroke.flags)
        let recipient = try FocusedInput(self)
        let mount = recipient.mount
        let answer = try recipient.host.checkedObservation {
            let (_, event, confirm) = try mount.prepareInput(for: .typing) {
                let event = try stroke.event(.keyDown, in: mount.window)
                try recipient.validate()
                try shortcut.requireButton(nil, in: mount.root)
                return event
            }
            try recipient.confirmFocus()
            @MainActor func confirmDelivery() throws {
                try shortcut.requireButton(nil, in: mount.root)
                try recipient.confirmRecipient()
                try confirm()
            }
            let handled = try recipient.host.deliver(validating: confirmDelivery) {
                mount.window.performKeyEquivalent(with: event)
            }
            try recipient.finish()
            if !handled {
                let unchanged = try onRefusal()
                try recipient.finish()
                guard unchanged else {
                    throw AppKitTestError(
                        .rejected, "The window declined the shortcut but the state changed.")
                }
            }
            try shortcut.requireButton(nil, in: mount.root)
            try recipient.confirmFocus()
            return handled
        }
        try recipient.confirmRecipient()
        return answer
    }

    /// Offer a US Command letter, optionally shifted, through the hidden
    /// window containing this uniquely bound button. Unlike a direct button
    /// offer, an ancestor or sibling can handle the key first. Require all
    /// handlers to be fixture-local. Check the action count and effect.
    /// The result is the window's answer. No menu search or fallback follows.
    public func performWindowKeyEquivalent(command character: Character) throws -> Bool {
        host?.remember("performWindowKeyEquivalent")
        let stroke = try Stroke(character: character, command: true)
        guard character.isLetter else {
            throw AppKitTestError(.unsupported, "Use a US Command letter for a window shortcut.")
        }
        let shortcut = PreparedWindow.Shortcut(
            String(character), keyCode: stroke.code, modifiers: stroke.flags)
        return try offerShortcut(throughWindow: shortcut) { _ in stroke }
    }
}

extension PreparedWindow.Shortcut {
    // Search all content buttons, including their cells. A different
    // button can deliver the very same effect. Arrow probes require none.
    @MainActor func requireButton(_ expected: NSButton?, in root: NSView) throws {
        var pending = [root]
        var found = false
        while let view = pending.popLast() {
            guard !(view is NSPopUpButton || view is NSStepper || view is NSSegmentedControl) else {
                throw AppKitTestError(
                    .unsupported, "Window shortcuts require content without pop-ups, steppers or segments.")
            }
            if let button = view as? NSButton {
                let match = matches(button.keyEquivalent, button.keyEquivalentModifierMask)
                if let cell = button.cell as? NSButtonCell,
                    matches(cell.keyEquivalent, cell.keyEquivalentModifierMask) != match
                {
                    throw PreparedWindow.Failure.invalidBinding
                }
                if match {
                    guard button === expected, !found, button.action != nil, button.target != nil else {
                        throw PreparedWindow.Failure.invalidBinding
                    }
                    found = true
                }
            }
            pending.append(contentsOf: view.subviews)
        }
        guard found == (expected != nil) else { throw PreparedWindow.Failure.invalidBinding }
    }
}
