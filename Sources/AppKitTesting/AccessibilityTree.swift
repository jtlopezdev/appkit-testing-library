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
    private let location: Owner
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

    func readValue() throws -> String? {
        // Reading an earlier match or checking access can reparent this
        // element. The value getter itself can do the same. Read it once.
        try location.confirm(item)
        guard Self.canReadValue(item) else { return nil }
        try location.confirm(item)
        let raw = item.accessibilityValue()
        try location.confirm(item)
        switch raw {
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

    func checkState() throws -> CheckState? {
        hasCheckState ? CheckState(value: try readValue()) : nil
    }

    func snapshot() throws -> AccessibilitySnapshot {
        AccessibilitySnapshot(
            role: role.rawValue, subrole: subrole?.rawValue, isEditable: editable,
            isFocused: focused, checkState: try checkState(),
            omittedChildren: omittedChildren, name: name, identifier: identifier,
            isEnabled: enabled, children: try children.map { try $0.snapshot() })
    }

    private init(
        _ item: any NSAccessibilityProtocol, children: [Node], omitted: Int, owner: Owner,
        content: NSView
    ) throws {
        omittedChildren = omitted
        subrole = item.accessibilitySubrole()
        self.item = item
        location = owner
        self.children = children
        role = item.accessibilityRole() ?? .unknown
        name =
            try Self.labelOrTitle(of: item) ?? Self.linkedTitle(of: item, in: content)
            ?? (role == .staticText ? Self.staticTextValue(of: item) : nil)
        identifier =
            Self.permits(#selector(NSAccessibilityProtocol.accessibilityIdentifier), on: item)
            ? Self.first(
                (item as? NSCell)?.controlView?.accessibilityIdentifier(), item.accessibilityIdentifier())
            : nil
        enabled = Self.isEnabled(item)
    }

    private static func isEnabled(_ item: any NSAccessibilityProtocol) -> Bool {
        let control = view(for: item) as? NSControl
        return item.isAccessibilityEnabled() && control?.isEnabled != false
            && control?.isAccessibilityEnabled() != false
    }

    func requireEnabled() throws {
        // A later sibling may have disabled a control or virtual action
        // after this node was inspected. Never upgrade a disabled snapshot.
        guard Self.permits(#selector(NSAccessibilityProtocol.isAccessibilityEnabled), on: item) else {
            throw AppKitTestError(.unsupported, "The control denied an enabled-state check.")
        }
        guard enabled, Self.isEnabled(item) else {
            throw AppKitTestError(
                .disabled, "The \(role.rawValue) \(name?.debugDescription ?? "<unnamed>") is disabled.")
        }
        try location.confirm(item)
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

    private struct Owner {
        let root: NSView
        let view: NSView?
        let superview: NSView?
        let readOnly: Bool

        @MainActor init(in root: NSView, view: NSView? = nil) {
            self.root = root
            self.view = view
            superview = view?.superview
            readOnly = view.map(Node.hasReadOnlyOwner) ?? false
        }

        @MainActor func confirm(_ item: any NSAccessibilityProtocol) throws {
            guard let current = try Node.owner(of: item, in: root), view === current.view,
                superview === current.superview, readOnly == current.readOnly
            else {
                throw AppKitTestError(.stale, "An accessibility item's owner changed during inspection.")
            }
        }
    }

    // Inspect the chain through virtual groups to the native owner.
    private static func owner(of item: any NSAccessibilityProtocol, in root: NSView) throws -> Owner? {
        func contains(_ view: NSView) -> Bool {
            !view.isHiddenOrHasHiddenAncestor && (view === root || view.isDescendant(of: root))
        }
        if let view = view(for: item) { return contains(view) ? Owner(in: root, view: view) : nil }
        if item is NSCell { return nil }
        if let window = item as? NSWindow { return window === root.window ? Owner(in: root) : nil }
        guard let virtual = item as? NSAccessibilityElement else { return Owner(in: root) }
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
            guard let parent = child.accessibilityParent() else { return Owner(in: root) }
            if let window = parent as? NSWindow { return window === root.window ? Owner(in: root) : nil }
            if let next = parent as? NSAccessibilityElement {
                child = next
                continue
            }
            guard let owner = parent as? any NSAccessibilityProtocol, let view = view(for: owner) else {
                throw AppKitTestError(.unsupported, "Cannot verify a virtual accessibility element's owner.")
            }
            guard contains(view) else { return nil }
            return Owner(in: root, view: view)
        }
    }

    @MainActor
    struct Traversal {
        let nodes: [Node]
        let hasConflictingParents: Bool
        let readOnly: Set<ObjectIdentifier>

        func requiresVisibleActivation(_ node: Node) -> Bool {
            node.subrole == .incrementArrow || node.subrole == .decrementArrow
                || readOnly.contains(ObjectIdentifier(node.item))
        }

        func requireTree() throws {
            guard !hasConflictingParents else {
                throw AppKitTestError(
                    .unsupported, "An accessibility child leads back to an ancestor or has multiple parents.")
            }
        }
    }

    static func tree(_ root: NSView) throws -> Traversal {
        guard !root.isHiddenOrHasHiddenAncestor else {
            return Traversal(nodes: [], hasConflictingParents: false, readOnly: [])
        }
        // A mounted table cell can refer to a caption outside its subtree.
        let content = root.window?.contentView ?? root
        // Keep ignored and transient objects alive and remember which list
        // exposed each child. Repetition within one list is harmless.
        struct Visit {
            let item: any NSAccessibilityProtocol
            let parent: Int?
            let owner: Owner
            var children: [Int] = []
        }
        var seen: [ObjectIdentifier: Int] = [:]
        var visited: [Visit] = []
        var conflict = false
        func visit(_ objects: [Any], parent: Int?, depth: Int) throws -> [Node] {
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
                    if let parent, visited[previous].parent != parent {
                        conflict = true
                        visited[parent].children.append(previous)
                    }
                    continue
                }
                guard let owner = try owner(of: item, in: root) else { continue }
                let index = visited.count
                seen[identity] = index
                visited.append(Visit(item: item, parent: parent, owner: owner))
                if let parent { visited[parent].children.append(index) }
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
                let children = try visit(readable, parent: index, depth: depth + 1)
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
        // A later sibling's getter can hide or reparent an earlier view,
        // move a cell to another control or redirect a virtual button. Check
        // ownership before the caller reads values or authorizes an action.
        var pending: [Int] = []
        for (index, entry) in visited.enumerated() {
            try entry.owner.confirm(entry.item)
            if entry.owner.readOnly { pending.append(index) }
        }
        // A child list can be the only link to a virtual action. Follow
        // every such path, including ignored groups and later references to
        // a shared subtree. Never let the order of traversal grant access.
        var readOnly = Set<ObjectIdentifier>()
        while let index = pending.popLast() {
            let entry = visited[index]
            if readOnly.insert(ObjectIdentifier(entry.item)).inserted {
                pending.append(contentsOf: entry.children)
            }
        }
        return Traversal(nodes: nodes, hasConflictingParents: conflict, readOnly: readOnly)
    }
}

@MainActor
extension Array where Element == Node {
    var flattened: [Node] { flatMap { [$0] + $0.children.flattened } }

    func diagnosticTree() throws -> String {
        let lines = try flatMap { try $0.snapshot().lines() }
        guard !lines.isEmpty else { return "<empty accessibility tree>" }
        let shown = lines.prefix(23).map { $0.count > 220 ? String($0.prefix(217)) + "..." : $0 }
        var text = shown.joined(separator: "\n")
        if lines.count > shown.count || shown != lines {
            text += "\nTree truncated. Call host.debugTree() for the complete hierarchy."
        }
        return text
    }

    func descriptionTree() throws -> String {
        let lines = try flatMap { try $0.snapshot().lines() }
        return lines.isEmpty ? "<empty accessibility tree>" : lines.joined(separator: "\n")
    }
}
