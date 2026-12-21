// SPDX-FileCopyrightText: 2026 AppKitTesting contributors
// SPDX-License-Identifier: MPL-2.0

import AppKit

extension PreparedWindow {
    /// Supply the characters and hardware code for the fixture's layout. For Option
    /// shortcuts such as ⌥⌘L pass "l" and the produced character separately.
    public struct Shortcut {
        let key: String
        let code: UInt16
        let modifiers: NSEvent.ModifierFlags
        let characters: String

        public init(
            _ key: String, keyCode: UInt16, modifiers: NSEvent.ModifierFlags = .command,
            characters: String? = nil
        ) {
            self.key = key
            self.code = keyCode
            self.modifiers = modifiers
            self.characters = characters ?? key
        }

        func matches(_ binding: String, _ flags: NSEvent.ModifierFlags) -> Bool {
            var effective = flags
            if binding != binding.lowercased() { effective.insert(.shift) }
            return binding.lowercased() == key.lowercased() && effective == modifiers
        }

        @MainActor func event(in window: NSWindow) throws -> NSEvent {
            guard window.windowNumber > 0, modifiers.contains(.command),
                modifiers.isSubset(of: [.command, .shift, .option]), key.count == 1,
                key.first?.isASCII == true, key.first?.isLetter == true,
                let event = NSEvent.keyEvent(
                    with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0,
                    windowNumber: window.windowNumber, context: nil, characters: characters,
                    charactersIgnoringModifiers: key, isARepeat: false, keyCode: code)
            else { throw Failure.invalidEvent }
            return event
        }
    }

    /// Offer a shortcut to a borrowed window once. The fixture owns every handler
    /// in this window. Require a local, explicitly targeted native button and check
    /// the observed effect independently of AppKit's answer.
    public func verify(
        _ shortcut: Shortcut, button: NSButton, effect: () throws -> Bool
    ) throws {
        try host.checkIsolation()
        let event = try shortcut.event(in: window)
        let state = try snapshot(of: button)
        guard !(button is NSPopUpButton), state.enabled, let action = button.action,
            let target = button.target, shortcut.matches(state.key, state.modifiers)
        else { throw Failure.invalidBinding }
        @MainActor func validate() throws {
            guard try snapshot(of: button) == state, button.target === target,
                button.action == action
            else { throw Failure.invalidBinding }
            try host.checkIsolation()
        }
        try checked {
            try validate()
            let handled = window.performKeyEquivalent(with: event)
            try validate()
            try verifyEffect(handled, effect)
        }
    }

    /// Offer a shortcut to the item's own detached menu. Use only fixture-owned
    /// menus with local callbacks. No main menu installation or responder fallback.
    public func verify(
        _ shortcut: Shortcut, item: NSMenuItem, target: AnyObject, effect: () throws -> Bool
    ) throws {
        try host.checkIsolation()
        let event = try shortcut.event(in: window)
        guard let menu = item.menu, let action = item.action else {
            throw Failure.invalidBinding
        }
        @MainActor func validate() throws {
            var root = menu
            while let parent = root.supermenu { root = parent }
            let matches = menu.items.filter {
                shortcut.matches($0.keyEquivalent, $0.keyEquivalentModifierMask)
            }
            guard root !== NSApp.mainMenu, root !== NSApp.windowsMenu, item.menu === menu,
                matches.count == 1, matches.first === item,
                item.isEnabled, !item.isHidden, !item.isAlternate, item.submenu == nil,
                item.action == action, item.target === target
            else { throw Failure.invalidBinding }
            try host.checkIsolation()
        }
        try checked {
            try validate()
            let handled = menu.performKeyEquivalent(with: event)
            try validate()
            try verifyEffect(handled, effect)
        }
    }

    private func verifyEffect(_ handled: Bool, _ effect: () throws -> Bool) throws {
        let observed = try effect()
        guard handled && observed else { throw Failure.effectMissing(handled: handled) }
    }
}
