// SPDX-FileCopyrightText: 2026 AppKitTesting contributors
// SPDX-License-Identifier: MPL-2.0

import AppKit

extension PreparedWindow {
    /// Inspect a leaf of a fixture-owned detached tree, including items with no shortcut.
    /// For automatic menus, ask only the explicit target's validator. Never update siblings
    /// or search the responder chain. Keep validators, menu delegates and actions local.
    public func menuItem(_ item: NSMenuItem, in root: NSMenu, target: AnyObject) throws -> MenuItem {
        try checkingMenu {
            let binding = try MenuBinding(item, shortcut: nil, target: target)
            guard binding.root === root else { throw Failure.invalidBinding }
            return try MenuItem(owner: self, binding: binding, target: target)
        }
    }

    /// One observation and one possible activation. Inspect again for the resulting state.
    @MainActor
    public final class MenuItem {
        public let title: String
        public let enabled: Bool
        public let hidden: Bool
        public let state: NSControl.StateValue
        private let owner: PreparedWindow
        private let binding: MenuBinding
        private let target: AnyObject
        private let automatic: Bool
        private let tag: Int
        private let argument: AnyObject?
        private var consumed = false

        // Preserve the original Objective-C box. Reading the Swift Any? property
        // can unbox a value type and manufacture a new reference on every read.
        private static func argument(of item: NSMenuItem) -> AnyObject? {
            item.perform(#selector(getter: NSMenuItem.representedObject))?.takeUnretainedValue()
        }

        fileprivate init(owner: PreparedWindow, binding: MenuBinding, target: AnyObject) throws {
            self.owner = owner
            self.binding = binding
            self.target = target
            let item = binding.item
            automatic = binding.menu.autoenablesItems
            tag = item.tag
            argument = Self.argument(of: item)
            enabled = try owner.validateItem(binding, target: target)
            title = item.title
            hidden = item.isHidden
            state = item.state
            try confirm()
            guard item.title == title, item.state == state, item.isHidden == hidden else {
                throw Failure.invalidBinding
            }
        }

        private func confirm() throws {
            guard binding.menu.autoenablesItems == automatic, binding.item.tag == tag,
                Self.argument(of: binding.item) === argument
            else { throw Failure.invalidBinding }
            try binding.validate()
            try requireLocalDestination(target, in: owner.window)
        }

        /// Ask the original menu to dispatch once. Requires a fresh enabled, visible
        /// item, one native send and the intended effect. A thrown error can follow
        /// delivery. Never retry. This bypasses keyboard and application routing.
        public func activate(effect: () throws -> Bool) throws {
            guard !consumed else {
                throw AppKitTestError(.stale, "This menu item offer has already been consumed.")
            }
            consumed = true
            try owner.checkingMenu {
                try confirm()
                guard enabled, !hidden, try owner.validateItem(binding, target: target) else {
                    throw Failure.invalidBinding
                }
                let menu = binding.menu
                let item = binding.item
                let index = menu.index(of: item)
                let receipt = MenuDispatch(
                    item: item, menu: menu, target: target, action: binding.action, key: binding.key)
                try owner.host.deliver(validating: {
                    try self.confirm()
                    guard index >= 0, menu.index(of: item) == index, item.isEnabled,
                        !item.isHiddenOrHasHiddenAncestor, item.title == self.title, item.state == self.state
                    else { throw Failure.invalidBinding }
                }) {
                    receipt.observe(in: binding.menus) {
                        menu.performActionForItem(at: index)
                    }
                }
                try confirm()
                try receipt.requireSingleDispatch()
                guard try effect() else { throw Failure.effectMissing(handled: true) }
                try confirm()
            }
        }
    }

    private func validateItem(_ binding: MenuBinding, target: AnyObject) throws -> Bool {
        try binding.validate()
        let mount = try host.context()
        try mount.requireLocalMenuTarget(target, action: binding.action, rechecking: binding.validate)
        try host.checkIsolation()
        let item = binding.item
        var valid = true
        if binding.menu.autoenablesItems {
            if let validator = target as? NSMenuItemValidation {
                valid = validator.validateMenuItem(item)
            } else if let validator = target as? NSUserInterfaceValidations {
                valid = validator.validateUserInterfaceItem(item)
            }
        }
        try host.checkIsolation()
        try mount.requireLocalMenuTarget(target, action: binding.action, rechecking: binding.validate)
        return valid && item.isEnabled
    }
}
