// SPDX-FileCopyrightText: 2026 AppKitTesting contributors
// SPDX-License-Identifier: MPL-2.0

import AppKit

extension PreparedWindow {
    /// Supply the characters and hardware code for the fixture's layout. For Option
    /// shortcuts such as ⌥⌘L pass "l" and the produced character separately.
    /// For ⇧⌘G use "G" and [.command, .shift]. The default characters
    /// are lowercase while charactersIgnoringModifiers preserves Shift.
    /// An uppercase key without Shift is rejected. The menu item's literal
    /// key and modifier mask must stay fixed. A lowercase menu item with
    /// an explicit Shift mask can decline the shifted event in a detached menu.
    public struct Shortcut {
        let key: String
        let code: UInt16
        let modifiers: NSEvent.ModifierFlags
        let characters: String
        let arrow: AppKitHost.Key?

        public init(
            _ key: String, keyCode: UInt16, modifiers: NSEvent.ModifierFlags = .command,
            characters: String? = nil
        ) {
            self.key = modifiers.contains(.shift) ? key.uppercased() : key
            self.code = keyCode
            self.modifiers = modifiers
            self.characters = characters ?? key.lowercased()
            arrow = nil
        }

        /// A Command-arrow binding with optional Shift. The host supplies the
        /// same function and numeric pad flags as it does for editing keys.
        public init(commandArrow key: AppKitHost.Key, extendingSelection: Bool = false) throws {
            guard [.upArrow, .downArrow, .leftArrow, .rightArrow].contains(key) else {
                throw Failure.invalidEvent
            }
            modifiers = extendingSelection ? [.command, .shift] : .command
            let stroke = Stroke(key, modifiers: modifiers, includeNumericPad: false)
            self.key = stroke.charactersIgnoringModifiers
            code = stroke.code
            characters = stroke.characters
            arrow = key
        }

        func matches(_ binding: String, _ flags: NSEvent.ModifierFlags) -> Bool {
            var effective = flags
            // AppKit can match arrow items with or without these hardware
            // flags. Neither spelling should hide a competing shortcut.
            if arrow != nil { effective.subtract([.function, .numericPad]) }
            if binding != binding.lowercased() { effective.insert(.shift) }
            return binding.lowercased() == key.lowercased() && effective == modifiers
        }

        // Detached NSMenu can match a literal lowercase key despite a
        // Shift mask on the item. Count it as competition for the plain
        // shortcut, never as permission to activate the shifted item.
        func competesInMenu(_ binding: String, _ flags: NSEvent.ModifierFlags) -> Bool {
            matches(binding, flags)
                || (arrow == nil && !modifiers.contains(.shift) && key == key.lowercased()
                    && binding == key && flags == modifiers.union(.shift))
        }

        @MainActor func event(in window: NSWindow, numericPad: Bool = true) throws -> NSEvent {
            if let arrow {
                return try Stroke(arrow, modifiers: modifiers, includeNumericPad: numericPad)
                    .event(.keyDown, in: window)
            }
            let number = window.windowNumber
            guard number > 0, modifiers.contains(.command),
                modifiers.isSubset(of: [.command, .shift, .option]), key.count == 1,
                key.first?.isASCII == true, key.first?.isLetter == true,
                modifiers.contains(.shift) || key == key.lowercased(),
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
        let state = try snapshot(of: button)
        guard !(button is NSPopUpButton), state.enabled, let action = button.action,
            let target = button.target, shortcut.matches(state.key, state.modifiers)
        else { throw Failure.invalidBinding }
        @MainActor func validate() throws {
            try requireContent(button)
            try shortcut.requireButton(button, in: mount.root)
            guard try !hasShortcutHandler(below: button), try snapshot(of: button) == state,
                button.target === target, button.action == action
            else { throw Failure.invalidBinding }
            try host.checkIsolation()
        }
        try checked {
            let event = try shortcut.event(in: window, numericPad: host.arrowKeysIncludeNumericPad)
            try mount.requireLocalTarget(button, rechecking: validate)
            let handled = try host.deliver { window.performKeyEquivalent(with: event) }
            try validate()
            try requireLocalDestination(target, in: window)
            try verifyEffect(handled, effect)
            try validate()
            try requireLocalDestination(target, in: window)
        }
    }

    /// Offer once to the item's own menu. The binding must be unique in the
    /// entire detached tree. Keep its root alive. Use the overload taking a
    /// root to exercise that menu's own routing before reaching the submenu.
    public func verify(
        _ shortcut: Shortcut, item: NSMenuItem, target: AnyObject, effect: () throws -> Bool
    ) throws {
        try verifyMenu(shortcut, root: nil, item: item, target: target, effect: effect)
    }

    /// Offer once through a fixture-owned detached root. Requires AppKit's
    /// will/did dispatch notifications for the expected item, literal key,
    /// modifier mask, target and action. Check the intended receiver's own effect. Keep handlers local. Never
    /// retry a failure. This bypasses the application and window shortcut search.
    public func verify(
        _ shortcut: Shortcut, in root: NSMenu, item: NSMenuItem, target: AnyObject,
        effect: () throws -> Bool
    ) throws {
        try verifyMenu(shortcut, root: root, item: item, target: target, effect: effect)
    }

    private func verifyMenu(
        _ shortcut: Shortcut, root: NSMenu?, item: NSMenuItem, target: AnyObject,
        effect: () throws -> Bool
    ) throws {
        try checkingMenu {
            let mount = try host.context()
            let binding = try MenuBinding(item, shortcut: shortcut, target: target)
            guard root == nil || root === binding.root else { throw Failure.invalidBinding }
            let event = try shortcut.event(in: window, numericPad: host.arrowKeysIncludeNumericPad)
            try mount.requireLocalMenuTarget(target, action: binding.action) {
                try binding.validate()
                try host.checkIsolation()
            }
            let receipt = MenuDispatch(
                item: item, menu: binding.menu, target: target, action: binding.action, key: binding.key)
            let handled = try host.deliver(validating: binding.validate) {
                receipt.observe(in: binding.menus) {
                    (root ?? binding.menu).performKeyEquivalent(with: event)
                }
            }
            try binding.validate()
            try requireLocalDestination(target, in: window)
            try verifyEffect(handled, effect)
            try receipt.requireSingleDispatch()
            try binding.validate()
            try requireLocalDestination(target, in: window)
        }
    }

    private func verifyEffect(_ handled: Bool, _ effect: () throws -> Bool) throws {
        let observed = try effect()
        guard handled && observed else { throw Failure.effectMissing(handled: handled) }
    }
}
