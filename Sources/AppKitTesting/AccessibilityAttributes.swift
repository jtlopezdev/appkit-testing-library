// SPDX-FileCopyrightText: 2026 AppKitTesting contributors
// SPDX-License-Identifier: MPL-2.0

import AppKit

// AppKit can list a cell in process and report a control's attributes
// to an external accessibility client. Keep the listed object's identity.
// Only the control's own cell can participate in the same observation.
@MainActor
struct AccessibilityAttributes {
    private let item: any NSAccessibilityProtocol
    private let control: NSControl?
    private let cell: NSCell?

    init(_ item: any NSAccessibilityProtocol) {
        self.item = item
        if let cell = item as? NSCell, let owner = cell.controlView as? NSControl, owner.cell === cell {
            self.control = owner
            self.cell = cell
        } else if let owner = item as? NSControl, let cell = owner.cell, cell.controlView === owner {
            self.control = owner
            self.cell = cell
        } else {
            self.control = nil
            self.cell = nil
        }
    }

    private func requirePair() throws {
        if let control, let cell, control.cell !== cell || cell.controlView !== control {
            throw AppKitTestError(.stale, "The control changed its cell during the accessibility read.")
        }
    }

    func allows(_ selector: Selector) -> Bool {
        Node.permits(selector, on: item)
            && (item !== control || cell?.isAccessibilitySelectorAllowed(selector) != false)
    }

    private var reportedSubrole: NSAccessibility.Subrole? {
        let subrole = item.accessibilitySubrole()
        if let cell = item as? NSCell, cell.controlView?.accessibilitySubrole() == .secureTextField {
            return .secureTextField
        }
        if item === control, cell?.accessibilitySubrole() == .secureTextField { return .secureTextField }
        return subrole
    }

    func readSubrole() throws -> NSAccessibility.Subrole? {
        guard allows(#selector(NSAccessibilityProtocol.accessibilitySubrole)) else {
            throw AppKitTestError(.unsupported, "A control denied accessibility role or state inspection.")
        }
        return reportedSubrole
    }

    private var view: NSView? { (item as? NSCell)?.controlView ?? item as? NSView }

    var allowsValue: Bool {
        !(view is NSSecureTextField) && (view as? NSTextView)?.isFieldEditor != true
            && allows(#selector(NSAccessibilityProtocol.accessibilitySubrole))
            && reportedSubrole != .secureTextField
            && allows(#selector(NSAccessibilityProtocol.accessibilityValue))
    }

    enum Purpose { case value, caption, linkedCell }

    func readValue(for purpose: Purpose, confirm: () throws -> Void) throws -> Any? {
        func permitted() -> Bool {
            allowsValue
                && (purpose == .value
                    || ((view as? NSTextField)?.isEditable != true
                        && (view as? NSTextView)?.isEditable != true))
        }
        guard permitted() else { return nil }
        try confirm()
        try requirePair()
        let value = purpose == .linkedCell ? item.accessibilityValue() : exposedValue()
        try requirePair()
        try confirm()
        guard permitted() else {
            throw AppKitTestError(.stale, "The accessibility value became restricted during inspection.")
        }
        try requirePair()
        try confirm()
        return value
    }

    private func exposedValue() -> Any? {
        guard let control, item === cell else { return item.accessibilityValue() }
        // NSTextField forwards its default getter to its cell. An override
        // may intentionally expose a different string, an empty one or nil.
        if let field = control as? NSTextField { return field.accessibilityValue() }
        let native: NSControl.Type
        switch control {
        case is NSPopUpButton: return item.accessibilityValue()
        case is NSButton: native = NSButton.self
        case is NSSlider: native = NSSlider.self
        default: return item.accessibilityValue()
        }
        // The default owner getter can return nil even when the cell
        // reports a state. Only fall back for that native implementation.
        let selector = #selector(NSAccessibilityProtocol.accessibilityValue)
        let value = control.accessibilityValue()
        if value != nil || control.method(for: selector) != native.instanceMethod(for: selector) {
            return value
        }
        return item.accessibilityValue()
    }

    func labelOrTitle() throws -> String? {
        let name = readName()
        try requirePair()
        return name
    }

    private func readName() -> String? {
        let button = control as? NSButton
        if allows(#selector(NSAccessibilityProtocol.accessibilityLabel)) {
            let primary = (item as? NSCell)?.controlView?.accessibilityLabel()
            let label = item.accessibilityLabel()
            if let result = Node.first(primary, label) {
                // In the absence of an explicit label, both button and
                // cell can return the painted caption as their label. The
                // accessibility title can differ or be deliberately absent.
                if button == nil || button is NSPopUpButton || primary != label
                    || (cell as? NSButtonCell)?.title != result
                {
                    return result
                }
            }
        }
        guard allows(#selector(NSAccessibilityProtocol.accessibilityTitle)) else { return nil }
        if let button, !(button is NSPopUpButton) { return Node.first(button.accessibilityTitle()) }
        return Node.first(item.accessibilityTitle())
    }
}
