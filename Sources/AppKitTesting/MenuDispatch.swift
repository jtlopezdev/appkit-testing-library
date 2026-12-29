// SPDX-FileCopyrightText: 2026 AppKitTesting contributors
// SPDX-License-Identifier: MPL-2.0

import AppKit

// The literal spelling can affect dispatch even when the effective
// modifiers in the documented shortcut are identical.
struct MenuKey: Equatable {
    let value: String
    let modifiers: NSEvent.ModifierFlags

    @MainActor init(_ item: NSMenuItem) {
        value = item.keyEquivalent
        modifiers = item.keyEquivalentModifierMask
    }
}

extension PreparedWindow {
    // Reading a sibling menu's items can keep its submenu attached until
    // the next pool drains. A second build reusing that submenu would raise
    // an Objective-C exception. Drain our temporary objects before returning.
    func checkingMenu<T>(_ body: () throws -> T) throws -> T {
        try checked { try autoreleasepool(invoking: body) }
    }

    /// Keep the original path alive. A submenu's supermenu is a weak link.
    @MainActor
    struct MenuBinding {
        let item: NSMenuItem
        let menu: NSMenu
        let root: NSMenu
        let action: Selector
        let target: AnyObject?
        let shortcut: Shortcut?
        let key: MenuKey
        let menus: [NSMenu]
        private let ancestors: [NSMenuItem]

        init(_ item: NSMenuItem, shortcut: Shortcut?, target: AnyObject?) throws {
            guard let menu = item.menu, let action = item.action else { throw Failure.invalidBinding }
            self.item = item
            self.menu = menu
            self.action = action
            self.target = target
            self.shortcut = shortcut
            key = MenuKey(item)
            (root, ancestors) = try Self.path(from: menu)
            menus = try Self.scan(root, matching: shortcut, expected: item)
            try confirm()
        }

        func validate() throws {
            let current = try Self.scan(root, matching: shortcut, expected: item)
            guard current.elementsEqual(menus, by: { $0 === $1 }) else { throw Failure.invalidBinding }
            try confirm()
        }

        private func confirm() throws {
            let (current, path) = try Self.path(from: menu)
            guard current === root, path.elementsEqual(ancestors, by: { $0 === $1 }),
                MenuKey(item) == key, shortcut?.matches(key.value, key.modifiers) != false,
                item.menu === menu, shortcut == nil || (item.isEnabled && !item.isHiddenOrHasHiddenAncestor),
                !item.isAlternate, item.submenu == nil, item.action == action, item.target === target
            else { throw Failure.invalidBinding }
        }

        private static func path(from menu: NSMenu) throws -> (NSMenu, [NSMenuItem]) {
            var next = menu
            var path: [NSMenuItem] = []
            var seen = Set<ObjectIdentifier>()
            while let parent = next.supermenu {
                guard seen.insert(ObjectIdentifier(next)).inserted,
                    let holder = parent.items.first(where: { $0.submenu === next }),
                    holder.isEnabled, !holder.isHidden, !holder.isAlternate
                else { throw Failure.invalidBinding }
                path.append(holder)
                next = parent
            }
            guard next !== NSApp.mainMenu, next !== NSApp.windowsMenu,
                next !== NSApp.servicesMenu, next !== NSApp.helpMenu
            else { throw Failure.invalidBinding }
            return (next, path)
        }

        // A hidden item can opt in to matching key equivalents. Refuse any
        // competing binding instead of guessing which one AppKit would use.
        private static func scan(_ root: NSMenu, matching shortcut: Shortcut?, expected: NSMenuItem)
            throws -> [NSMenu]
        {
            var pending = [root]
            var menus: [NSMenu] = []
            var seen = Set<ObjectIdentifier>()
            var found = false
            while let menu = pending.popLast() {
                guard seen.insert(ObjectIdentifier(menu)).inserted else { throw Failure.invalidBinding }
                menus.append(menu)
                for item in menu.items {
                    if let child = item.submenu { pending.append(child) }
                    if shortcut?.competesInMenu(item.keyEquivalent, item.keyEquivalentModifierMask)
                        ?? (item === expected)
                    {
                        guard !found, item === expected else { throw Failure.invalidBinding }
                        found = true
                    }
                }
            }
            guard found else { throw Failure.invalidBinding }
            return menus
        }
    }
}

/// Observe only this fixture's menus and only during this synchronous offer.
/// AppKit's Boolean alone cannot distinguish interception from item dispatch.
@MainActor
final class MenuDispatch: NSObject {
    private let item: NSMenuItem
    private let menu: NSMenu
    private let target: AnyObject
    private let action: Selector
    private let key: MenuKey
    private var events: [Notification.Name] = []
    private var unexpected = false

    init(item: NSMenuItem, menu: NSMenu, target: AnyObject, action: Selector, key: MenuKey) {
        self.item = item
        self.menu = menu
        self.target = target
        self.action = action
        self.key = key
    }

    func observe<Result>(in menus: [NSMenu], offer: () -> Result) -> Result {
        let center = NotificationCenter.default
        for menu in menus {
            for name in [NSMenu.willSendActionNotification, NSMenu.didSendActionNotification] {
                center.addObserver(self, selector: #selector(record), name: name, object: menu)
            }
        }
        defer { center.removeObserver(self) }
        return offer()
    }

    @objc private func record(_ note: Notification) {
        // A menu override can restore the binding before the offer returns.
        if note.object as? NSMenu !== menu || note.userInfo?["MenuItem"] as? NSMenuItem !== item
            || item.target !== target || item.action != action || MenuKey(item) != key
        {
            unexpected = true
        }
        events.append(note.name)
    }

    func requireSingleDispatch() throws {
        guard !unexpected, events == [NSMenu.willSendActionNotification, NSMenu.didSendActionNotification]
        else {
            throw AppKitTestError(
                .rejected,
                "Expected one AppKit dispatch with the original item, key, modifiers, target and action.")
        }
    }
}
