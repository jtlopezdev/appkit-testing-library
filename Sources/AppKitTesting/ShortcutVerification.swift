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
            let number = window.windowNumber
            guard number > 0, modifiers.contains(.command),
                modifiers.isSubset(of: [.command, .shift, .option]), key.count == 1,
                key.first?.isASCII == true, key.first?.isLetter == true,
                let event = NSEvent.keyEvent(
                    with: .keyDown, location: .zero, modifierFlags: modifiers,
                    timestamp: ProcessInfo.processInfo.systemUptime,
                    windowNumber: number, context: nil, characters: characters,
                    charactersIgnoringModifiers: key, isARepeat: false, keyCode: code)
            else { throw Failure.invalidEvent }
            guard event.window === window else {
                throw AppKitTestError(.isolation, "The shortcut event belongs to another window.")
            }
            return event
        }
    }

    /// Offer a shortcut to a borrowed window once. The fixture owns every handler
    /// in this window. Require a local, explicitly targeted native button and check
    /// the observed effect independently of AppKit's answer.
    public func verify(
        _ shortcut: Shortcut, button: NSButton, effect: () throws -> Bool
    ) throws {
        let mount = try host.context()
        let event = try shortcut.event(in: window)
        let state = try snapshot(of: button)
        guard !(button is NSPopUpButton), state.enabled, let action = button.action,
            let target = button.target, shortcut.matches(state.key, state.modifiers)
        else { throw Failure.invalidBinding }
        @MainActor func validate() throws {
            try requireContent(button)
            try requireUniqueButton(button, in: mount.root, shortcut: shortcut)
            guard try !hasShortcutHandler(below: button), try snapshot(of: button) == state,
                button.target === target, button.action == action
            else { throw Failure.invalidBinding }
            try host.checkIsolation()
        }
        try checked {
            try mount.requireLocalTarget(button, rechecking: validate)
            let handled = try host.deliver { window.performKeyEquivalent(with: event) }
            try validate()
            try requireLocalDestination(target, in: window)
            try verifyEffect(handled, effect)
        }
    }

    // A window offer searches the content tree. A sibling with the same
    // binding can handle the event and satisfy the very same postcondition.
    private func requireUniqueButton(_ expected: NSButton, in root: NSView, shortcut: Shortcut)
        throws
    {
        var pending = [root]
        while let view = pending.popLast() {
            if let other = view as? NSButton, other !== expected,
                shortcut.matches(other.keyEquivalent, other.keyEquivalentModifierMask)
            {
                throw Failure.invalidBinding
            }
            pending.append(contentsOf: view.subviews)
        }
    }

    /// Offer a shortcut to the item's own detached menu. Use only fixture-owned
    /// menus with local callbacks. No main menu installation or responder fallback.
    public func verify(
        _ shortcut: Shortcut, item: NSMenuItem, target: AnyObject, effect: () throws -> Bool
    ) throws {
        let mount = try host.context()
        let event = try shortcut.event(in: window)
        guard let menu = item.menu, let action = item.action else {
            throw Failure.invalidBinding
        }
        @MainActor func validate() throws {
            _ = try detachedRoot(of: menu)
            guard try uniqueItem(in: menu, shortcut: shortcut) === item, item.menu === menu,
                item.isEnabled, !item.isHidden, !item.isAlternate, item.submenu == nil,
                item.action == action, item.target === target
            else { throw Failure.invalidBinding }
            try host.checkIsolation()
        }
        try checked {
            try validate()
            try mount.requireLocalMenuTarget(target, action: action, rechecking: validate)
            let handled = try host.deliver { menu.performKeyEquivalent(with: event) }
            try validate()
            try requireLocalDestination(target, in: window)
            try verifyEffect(handled, effect)
        }
    }

    func detachedRoot(of menu: NSMenu) throws -> NSMenu {
        var root = menu
        while let parent = root.supermenu { root = parent }
        guard root !== NSApp.mainMenu, root !== NSApp.windowsMenu,
            root !== NSApp.servicesMenu, root !== NSApp.helpMenu
        else { throw Failure.invalidBinding }
        return root
    }

    func uniqueItem(in menu: NSMenu, shortcut: Shortcut) throws -> NSMenuItem? {
        var pending = [menu]
        var match: NSMenuItem?
        while let next = pending.popLast() {
            for item in next.items {
                if let submenu = item.submenu { pending.append(submenu) }
                if shortcut.matches(item.keyEquivalent, item.keyEquivalentModifierMask) {
                    guard match == nil else { throw Failure.invalidBinding }
                    match = item
                }
            }
        }
        return match
    }

    private func verifyEffect(_ handled: Bool, _ effect: () throws -> Bool) throws {
        let observed = try effect()
        guard handled && observed else { throw Failure.effectMissing(handled: handled) }
    }
}
