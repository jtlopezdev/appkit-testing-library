// SPDX-FileCopyrightText: 2026 AppKitTesting contributors
// SPDX-License-Identifier: MPL-2.0

import AppKit

extension PreparedWindow {
    /// Verify a detached menu's implicit Command-A for an already focused editable
    /// field. Offer the binding once to its current field editor in an isolated menu.
    /// The field must have some unselected text. The source menu stays untouched.
    /// Use a visible test for application target selection, validation and precedence.
    public func verifySelectAll(_ item: NSMenuItem, in field: Element) throws {
        let (node, request) = try checkingMenu {
            let (owner, node) = try field.activationTarget()
            guard owner === host else { throw Failure.outsideWindow }
            try field.requireSelectionAccess(to: node, in: owner)
            guard let input = try node.editableView() as? NSTextField,
                let text = try node.readValue(), !text.isEmpty
            else { throw AppKitTestError(.unsupported, "Select All needs a nonempty editable field.") }
            let editor = try field.selectionEditor(
                for: node, in: owner, checkingCenter: false, matching: text)
            let full = NSRange(location: 0, length: text.utf16.count)
            guard editor.isFieldEditor, editor.selectedRange() != full else {
                throw AppKitTestError(.unsupported, "Start with some unselected text in the field editor.")
            }
            @MainActor func confirmDestination() throws {
                try field.confirmSelectionDestination(node, editor: editor, text: text)
            }
            try offerSelectAll(item, to: editor, fullRange: full, beforeDelivery: confirmDestination) {
                let current = try field.selectionEditor(
                    for: node, in: owner, checkingCenter: false, matching: text)
                guard current === editor, input.currentEditor() === editor, editor.isFieldEditor else {
                    throw Failure.focusChanged
                }
            }
            try field.verifySelection(full, in: editor, text: text)
            return (node, SelectionRequest(editor: editor, range: full, text: text))
        }
        try field.confirmSelectionDestination(node, editor: request.editor, text: request.text)
        try request.checkEditor()
        guard node.focused, window.firstResponder === request.editor else { throw Failure.focusChanged }
    }

    private func offerSelectAll(
        _ item: NSMenuItem, to editor: NSTextView, fullRange: NSRange, beforeDelivery: () throws -> Void,
        checkEditor: () throws -> Void
    ) throws {
        let shortcut = Shortcut("a", keyCode: 0)
        let action = #selector(NSText.selectAll(_:))
        let binding = try MenuBinding(item, shortcut: shortcut, target: nil)
        let event = try shortcut.event(in: window)
        @MainActor func validate() throws {
            try binding.validate()
            guard binding.action == action,
                item.keyEquivalent == "a", item.keyEquivalentModifierMask == .command
            else { throw Failure.invalidBinding }
            try checkEditor()
        }

        try validate()
        // Copy only the verified binding. Do not copy a subclass, a target or a submenu.
        let isolated = NSMenu()
        isolated.autoenablesItems = false
        let local = isolated.addItem(withTitle: "Select All", action: action, keyEquivalent: "a")
        local.target = editor
        let mount = try host.context()
        try mount.requireLocalMenuTarget(editor, action: action, rechecking: validate)
        // Menu inspection can select all the text before we offer the shortcut.
        func confirmIncompleteSelection() throws {
            guard editor.selectedRange() != fullRange else {
                throw AppKitTestError(.stale, "The text became fully selected during shortcut validation.")
            }
        }
        try confirmIncompleteSelection()
        let receipt = MenuDispatch(
            item: local, menu: isolated, target: editor, action: action, key: MenuKey(local))
        @MainActor func confirmDelivery() throws {
            try beforeDelivery()
            try confirmIncompleteSelection()
        }
        let handled = try host.deliver(validating: confirmDelivery) {
            receipt.observe(in: [isolated]) { isolated.performKeyEquivalent(with: event) }
        }
        try validate()
        guard handled else { throw Failure.effectMissing(handled: false) }
        try receipt.requireSingleDispatch()
    }
}
