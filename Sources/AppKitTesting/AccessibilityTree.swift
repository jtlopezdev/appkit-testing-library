// SPDX-FileCopyrightText: 2026 AppKitTesting contributors
// SPDX-License-Identifier: MPL-2.0

import AppKit

/// Semantic AXValue of a checkbox, switch or radio button. Unavailable values stay nil.
public enum CheckState: String, Codable, CaseIterable, Sendable {
    case off, on, mixed

    init?(value: String?) {
        switch value {
        case "0": self = .off
        case "1": self = .on
        case "2": self = .mixed
        default: return nil
        }
    }
}

/// A serializable view of an accessibility node. It omits editable values.
public struct AccessibilitySnapshot: Codable, Equatable, Sendable {
    public let role: String
    public let subrole: String?
    public let isEditable: Bool?
    public let isFocused: Bool
    public let checkState: CheckState?
    /// Opaque AppKit children unavailable through the public in-process protocol.
    public let omittedChildren: Int
    public let name: String?
    public let identifier: String?
    public let isEnabled: Bool
    public let children: [Self]

    func lines(depth: Int = 0) -> [String] {
        var line = String(repeating: "  ", count: depth) + role
        if let subrole { line += " (" + subrole + ")" }
        line += " " + (name?.debugDescription ?? "<unnamed>")
        if let identifier { line += " id=" + identifier.debugDescription }
        if isEditable == true && !isEnabled {
            line += " [editable, AXEnabled=false]"
        } else if !isEnabled {
            line += " [disabled]"
        }
        if isEditable == false { line += " [read-only]" }
        if isFocused { line += " [focused]" }
        if let checkState { line += " [" + checkState.rawValue + "]" }
        if omittedChildren > 0 { line += " [\(omittedChildren) opaque children]" }
        return [line] + children.flatMap { $0.lines(depth: depth + 1) }
    }
}

@MainActor
struct Node {
    let item: any NSAccessibilityProtocol
    let requiresVisibleActivation: Bool
    let role: NSAccessibility.Role
    let subrole: NSAccessibility.Subrole?
    let omittedChildren: Int
    let name: String?
    let enabled: Bool
    let identifier: String?
    let children: [Node]

    var view: NSView? { Self.view(for: item) }

    // AppKit frequently exposes the cell as the accessible object. Only its
    // owning control is eligible to supply the corresponding view metadata.
    private static func view(for item: any NSAccessibilityProtocol) -> NSView? {
        (item as? NSCell)?.controlView ?? (item as? NSView)
    }

    var editable: Bool? {
        if let field = view as? NSTextField, role == .textField,
            item === field || item === field.cell
        {
            return field.isEditable
        }
        if let editor = view as? NSTextView, role == .textArea { return editor.isEditable }
        return nil
    }

    var value: String? {
        guard Self.canReadValue(item) else {
            return nil
        }
        switch item.accessibilityValue() {
        case let string as String: return string
        case let number as NSNumber: return number.stringValue
        default: return nil
        }
    }

    var focused: Bool {
        guard let view, let responder = view.window?.firstResponder else { return false }
        return responder === view || (view as? NSControl)?.currentEditor() === responder
    }

    static func permits(_ selector: Selector, on item: any NSAccessibilityProtocol) -> Bool {
        guard item.isAccessibilitySelectorAllowed(selector) else { return false }
        guard let owner = (item as? NSCell)?.controlView else { return true }
        return owner.isAccessibilitySelectorAllowed(selector)
    }

    private static func canReadValue(_ item: any NSAccessibilityProtocol) -> Bool {
        !(view(for: item) is NSSecureTextField)
            && (view(for: item) as? NSTextView)?.isFieldEditor != true
            && permits(#selector(NSAccessibilityProtocol.accessibilitySubrole), on: item)
            && item.accessibilitySubrole() != .secureTextField
            && permits(#selector(NSAccessibilityProtocol.accessibilityValue), on: item)
    }

    var hasCheckState: Bool {
        role == .checkBox || role == .radioButton || (role == .button && subrole == .switch)
    }

    var checkState: CheckState? { hasCheckState ? CheckState(value: value) : nil }

    var snapshot: AccessibilitySnapshot {
        AccessibilitySnapshot(
            role: role.rawValue, subrole: subrole?.rawValue, isEditable: editable,
            isFocused: focused, checkState: checkState,
            omittedChildren: omittedChildren, name: name, identifier: identifier,
            isEnabled: enabled, children: children.map(\.snapshot))
    }

    private init(
        _ item: any NSAccessibilityProtocol, children: [Node], omitted: Int, owner: Owner,
        content: NSView
    ) throws {
        omittedChildren = omitted
        subrole = item.accessibilitySubrole()
        requiresVisibleActivation =
            owner == .readOnly || subrole == .incrementArrow || subrole == .decrementArrow
        self.item = item
        self.children = children
        let view = Self.view(for: item)
        role = item.accessibilityRole() ?? .unknown
        name =
            try Self.labelOrTitle(of: item) ?? Self.linkedTitle(of: item, in: content)
            ?? (role == .staticText ? Self.staticTextValue(of: item) : nil)
        identifier =
            Self.permits(#selector(NSAccessibilityProtocol.accessibilityIdentifier), on: item)
            ? Self.first(
                (item as? NSCell)?.controlView?.accessibilityIdentifier(), item.accessibilityIdentifier())
            : nil
        let control = view as? NSControl
        enabled =
            item.isAccessibilityEnabled() && control?.isEnabled != false
            && control?.isAccessibilityEnabled() != false
    }

    private static func first(_ choices: String?...) -> String? {
        choices.compactMap { $0 }.first { !$0.isEmpty }
    }

    private static func labelOrTitle(of item: any NSAccessibilityProtocol) -> String? {
        if permits(#selector(NSAccessibilityProtocol.accessibilityLabel), on: item) {
            let owner = (item as? NSCell)?.controlView
            if let label = first(owner?.accessibilityLabel(), item.accessibilityLabel()) { return label }
        }
        guard permits(#selector(NSAccessibilityProtocol.accessibilityTitle), on: item) else { return nil }
        return first(item.accessibilityTitle())
    }

    private static func associatedTitle(of item: any NSAccessibilityProtocol)
        -> (any NSAccessibilityProtocol)?
    {
        guard permits(#selector(NSAccessibilityProtocol.accessibilityTitleUIElement), on: item) else {
            return nil
        }
        let owner = (item as? NSCell)?.controlView
        let link = owner?.accessibilityTitleUIElement() ?? item.accessibilityTitleUIElement()
        return link as? any NSAccessibilityProtocol
    }

    private static func linkedTitle(of item: any NSAccessibilityProtocol, in content: NSView) throws
        -> String?
    {
        guard let title = associatedTitle(of: item), try owner(of: title, in: content) != nil else {
            return nil
        }
        let name = titleText(title)
        // An AXTitleUIElement can outlive its association or move to a
        // different window while its own accessibility getters run.
        guard associatedTitle(of: item) === title, try owner(of: title, in: content) != nil else {
            throw AppKitTestError(.stale, "The associated title changed during inspection.")
        }
        return name
    }

    private static func titleText(_ title: any NSAccessibilityProtocol) -> String? {
        if let name = labelOrTitle(of: title) { return name }
        let cell = (title as? NSControl)?.cell
        let selector = #selector(NSAccessibilityProtocol.accessibilityRole)
        guard
            (permits(selector, on: title) && title.accessibilityRole() == .staticText)
                || cell.map({ permits(selector, on: $0) && $0.accessibilityRole() == .staticText }) == true
        else {
            return nil
        }
        if let value = staticTextValue(of: title) { return value }
        guard let cell else { return nil }
        return staticTextValue(of: cell)
    }

    // A mistaken AXStaticText role must not promote an editable value
    // into a name that appears in snapshots and query diagnostics.
    private static func staticTextValue(of item: any NSAccessibilityProtocol) -> String? {
        let view = view(for: item)
        guard (view as? NSTextField)?.isEditable != true, (view as? NSTextView)?.isEditable != true,
            canReadValue(item)
        else { return nil }
        return first(item.accessibilityValue() as? String)
    }

    // The AX hierarchy can skip native parents. Check the actual view chain
    // too, including when a descendant receives keyboard input directly.
    static func hasReadOnlyOwner(_ view: NSView) -> Bool {
        var current: NSView? = view
        while let ancestor = current {
            if ancestor is NSSegmentedControl || ancestor is NSStepper || ancestor is NSPopUpButton {
                return true
            }
            current = ancestor.superview
        }
        return false
    }

    private enum Owner {
        case local, readOnly

        @MainActor init(_ view: NSView) {
            self = Node.hasReadOnlyOwner(view) ? .readOnly : .local
        }
    }

    // Resolve the owner once. Controls may sit behind virtual groups, so
    // inspecting just the immediate parent can allow an unsafe activation.
    private static func owner(of item: any NSAccessibilityProtocol, in root: NSView) throws -> Owner? {
        func contains(_ view: NSView) -> Bool {
            !view.isHiddenOrHasHiddenAncestor && (view === root || view.isDescendant(of: root))
        }
        if let view = view(for: item) { return contains(view) ? Owner(view) : nil }
        if item is NSCell { return nil }
        if let window = item as? NSWindow { return window === root.window ? .local : nil }
        guard let virtual = item as? NSAccessibilityElement else { return .local }
        var child = virtual
        var ancestors = Set<ObjectIdentifier>()
        while true {
            guard ancestors.count < 128, ancestors.insert(ObjectIdentifier(child)).inserted,
                permits(#selector(NSAccessibilityProtocol.accessibilityParent), on: child)
            else {
                throw AppKitTestError(
                    .unsupported, "Cannot verify a virtual accessibility element's parent chain.")
            }
            // An explicit children list can be the only link for a virtual node.
            guard let parent = child.accessibilityParent() else { return .local }
            if let window = parent as? NSWindow { return window === root.window ? .local : nil }
            if let next = parent as? NSAccessibilityElement {
                child = next
                continue
            }
            guard let owner = parent as? any NSAccessibilityProtocol, let view = view(for: owner) else {
                throw AppKitTestError(.unsupported, "Cannot verify a virtual accessibility element's owner.")
            }
            guard contains(view) else { return nil }
            return Owner(view)
        }
    }

    struct Traversal {
        let nodes: [Node]
        let hasConflictingParents: Bool

        func requireTree() throws {
            guard !hasConflictingParents else {
                throw AppKitTestError(
                    .unsupported, "An accessibility child leads back to an ancestor or has multiple parents.")
            }
        }
    }

    static func tree(_ root: NSView) throws -> Traversal {
        guard !root.isHiddenOrHasHiddenAncestor else {
            return Traversal(nodes: [], hasConflictingParents: false)
        }
        // A mounted table cell can refer to a caption outside its subtree.
        let content = root.window?.contentView ?? root
        // Keep ignored and transient objects alive and remember which list
        // exposed each child. Repetition within one list is harmless.
        var seen: [ObjectIdentifier: (item: any NSAccessibilityProtocol, parent: ObjectIdentifier?)] = [:]
        var conflict = false
        func visit(_ objects: [Any], parent: ObjectIdentifier?, depth: Int) throws -> [Node] {
            guard depth < 128 else {
                throw AppKitTestError(.unsupported, "Accessibility tree exceeds 128 levels.")
            }
            var nodes: [Node] = []
            for object in objects {
                guard let item = object as? any NSAccessibilityProtocol else {
                    throw AppKitTestError(
                        .unsupported,
                        "An accessibility child does not implement NSAccessibilityProtocol. Inspect this hierarchy in a visible test."
                    )
                }
                let identity = ObjectIdentifier(item)
                if let previous = seen[identity] {
                    if previous.parent != parent { conflict = true }
                    continue
                }
                guard let owner = try owner(of: item, in: root) else { continue }
                seen[identity] = (item, parent)
                guard permits(#selector(NSAccessibilityProtocol.accessibilityChildren), on: item),
                    permits(#selector(NSAccessibilityProtocol.isAccessibilityElement), on: item)
                else {
                    throw AppKitTestError(.unsupported, "A control denied accessibility tree traversal.")
                }
                let exposed = item.accessibilityChildren() ?? []
                // Search and combo accessories, tab items and table rows can be opaque proxies.
                // Never manufacture their accessibility metadata from subviews.
                let hasProxies =
                    item is NSSearchFieldCell || item is NSComboBoxCell || item is NSTabView
                    || item is NSTableView || item is NSTableHeaderView
                let readable = hasProxies ? exposed.filter { $0 is any NSAccessibilityProtocol } : exposed
                let children = try visit(readable, parent: identity, depth: depth + 1)
                if item.isAccessibilityElement() {
                    guard permits(#selector(NSAccessibilityProtocol.accessibilityRole), on: item),
                        permits(#selector(NSAccessibilityProtocol.accessibilitySubrole), on: item),
                        permits(#selector(NSAccessibilityProtocol.isAccessibilityEnabled), on: item)
                    else {
                        throw AppKitTestError(
                            .unsupported, "A control denied accessibility role or state inspection.")
                    }
                    nodes.append(
                        try Node(
                            item, children: children, omitted: exposed.count - readable.count, owner: owner,
                            content: content))
                } else {
                    // Flattening an ignored node would lose its omissions and
                    // make an incomplete traversal look complete.
                    guard exposed.count == readable.count else {
                        throw AppKitTestError(
                            .unsupported, "An ignored container has opaque accessibility children.")
                    }
                    nodes.append(contentsOf: children)
                }
            }
            return nodes
        }
        let nodes = try visit([root], parent: nil, depth: 0)
        return Traversal(nodes: nodes, hasConflictingParents: conflict)
    }
}

@MainActor
extension Array where Element == Node {
    var flattened: [Node] { flatMap { [$0] + $0.children.flattened } }

    var diagnosticTree: String {
        let lines = flatMap { $0.snapshot.lines() }
        guard !lines.isEmpty else { return "<empty accessibility tree>" }
        let shown = lines.prefix(23).map { $0.count > 220 ? String($0.prefix(217)) + "..." : $0 }
        var text = shown.joined(separator: "\n")
        if lines.count > shown.count || shown != lines {
            text += "\nTree truncated. Call host.debugTree() for the complete hierarchy."
        }
        return text
    }

    var descriptionTree: String {
        let lines = flatMap { $0.snapshot.lines() }
        return lines.isEmpty ? "<empty accessibility tree>" : lines.joined(separator: "\n")
    }
}
