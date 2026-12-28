// SPDX-FileCopyrightText: 2026 AppKitTesting contributors
// SPDX-License-Identifier: MPL-2.0

import AppKit

// AX reports mixed as 2, while NSControl.StateValue.mixed is -1.
// Store the semantic name in snapshots, independent of both raw representations.
enum CheckState: String, Codable, Sendable {
    case off, on, mixed

    var native: NSControl.StateValue {
        switch self {
        case .off: .off
        case .on: .on
        case .mixed: .mixed
        }
    }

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
    // Store the underlying strings so Codable also preserves custom AppKit roles.
    let rawRole: String
    let rawSubrole: String?
    private enum CodingKeys: String, CodingKey {
        case rawRole = "role"
        case rawSubrole = "subrole"
        case encodedCheckState = "checkState"
        case isEditable, isFocused, omittedChildren, name, identifier, isEnabled, children
    }

    /// The accessibility role, such as `.button`.
    public var role: NSAccessibility.Role { .init(rawValue: rawRole) }
    /// The role refinement, if exposed, such as `.searchField`.
    public var subrole: NSAccessibility.Subrole? { rawSubrole.map { .init(rawValue: $0) } }
    /// Whether the native field or text view accepts edits. Nil for other elements.
    public let isEditable: Bool?
    /// Whether the view or its active field editor held keyboard focus at lookup.
    public let isFocused: Bool
    let encodedCheckState: CheckState?
    /// The reported state of a checkbox, switch or radio button, if available.
    public var checkState: NSControl.StateValue? { encodedCheckState?.native }
    /// Direct children excluded from this snapshot. This includes opaque AppKit
    /// children and the descendants intentionally skipped for a query candidate.
    public let omittedChildren: Int
    /// The accessible name used for matching. Editable text is excluded.
    public let name: String?
    /// An optional accessibility identifier. Multiple elements can share it.
    public let identifier: String?
    /// The enabled state at lookup. An editable text view can report false.
    public let isEnabled: Bool
    /// Included children in traversal order. Check `omittedChildren` before inferring absence.
    public let children: [Self]

    var diagnosticLabel: String {
        var line = rawRole
        if let subrole = rawSubrole { line += " (" + subrole + ")" }
        line += " " + (name?.debugDescription ?? "<unnamed>")
        if let identifier { line += " id=" + identifier.debugDescription }
        if isEditable == true && !isEnabled {
            line += " [editable, AXEnabled=false]"
        } else if !isEnabled {
            line += " [disabled]"
        }
        if isEditable == false { line += " [read-only]" }
        if isFocused { line += " [focused]" }
        if let encodedCheckState { line += " [" + encodedCheckState.rawValue + "]" }
        return line
    }

    func lines(depth: Int = 0) -> [String] {
        var line = String(repeating: "  ", count: depth) + diagnosticLabel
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
    // Includes the native owner of a virtual item. This is an identity
    // check only. A virtual item cannot use its ancestor's control APIs.
    var nativeOwner: NSView? { location.view }

    // AppKit frequently exposes the cell as the accessible object. Only its
    // owning control is eligible to supply the corresponding view metadata.
    private static func view(for item: any NSAccessibilityProtocol) -> NSView? {
        if let cell = item as? NSCell { return cell.controlView }
        return item as? NSView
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
        // A later getter cannot authorize a value that was protected
        // when this node was inspected. A fresh query can observe a change.
        guard subrole != .secureTextField else { return nil }
        let raw = try AccessibilityAttributes(item).readValue(for: .value) { try location.confirm(item) }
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

    var hasCheckState: Bool {
        role == .checkBox || role == .radioButton || (role == .button && subrole == .switch)
    }

    func checkState() throws -> CheckState? {
        hasCheckState ? CheckState(value: try readValue()) : nil
    }

    func snapshot(includingChildren: Bool = true) throws -> AccessibilitySnapshot {
        AccessibilitySnapshot(
            rawRole: role.rawValue, rawSubrole: subrole?.rawValue, isEditable: editable,
            isFocused: focused, encodedCheckState: try checkState(),
            omittedChildren: omittedChildren + (includingChildren ? 0 : children.count),
            name: name, identifier: identifier, isEnabled: enabled,
            children: includingChildren ? try children.map { try $0.snapshot() } : [])
    }

    private init(
        _ item: any NSAccessibilityProtocol, children: [Node], omitted: Int, owner: Owner,
        content: NSView
    ) throws {
        guard Self.permits(#selector(NSAccessibilityProtocol.accessibilityRole), on: item),
            Self.permits(#selector(NSAccessibilityProtocol.isAccessibilityEnabled), on: item)
        else {
            throw AppKitTestError(.unsupported, "A control denied accessibility role or state inspection.")
        }
        omittedChildren = omitted
        let attributes = AccessibilityAttributes(item)
        subrole = try attributes.readSubrole()
        self.item = item
        location = owner
        self.children = children
        role = item.accessibilityRole() ?? .unknown
        name =
            try attributes.labelOrTitle() ?? Self.linkedTitle(of: item, in: content)
            ?? (role == .staticText && subrole != .secureTextField
                ? Self.staticTextValue(of: item, location: owner) : nil)
        identifier =
            Self.permits(#selector(NSAccessibilityProtocol.accessibilityIdentifier), on: item)
            ? Self.first(
                (item as? NSCell)?.controlView?.accessibilityIdentifier(), item.accessibilityIdentifier())
            : nil
        enabled = Self.isEnabled(item)
    }

    // Later siblings can change a previously visited label or text view.
    // Check access after the entire traversal, then sample the native item's
    // identity again because the permission callback can also change it.
    func confirmReadableText() throws {
        guard AccessibilityAttributes(item).allowsValue,
            Self.permits(#selector(NSAccessibilityProtocol.isAccessibilityElement), on: item)
        else {
            throw AppKitTestError(.unsupported, "Text measurement requires readable content.")
        }
        guard try recheckIdentity().enabled == enabled else {
            throw AppKitTestError(.stale, "The text element changed during measurement.")
        }
    }

    // Check a single original item after callbacks without traversing the
    // whole tree again or reading the contents of a restricted editor.
    func recheckIdentity() throws -> Node {
        try location.confirm(item)
        guard Self.permits(#selector(NSAccessibilityProtocol.isAccessibilityElement), on: item),
            item.isAccessibilityElement()
        else { throw AppKitTestError(.stale, "The element left the accessibility tree.") }
        let current = try Node(item, children: [], omitted: 0, owner: location, content: location.root)
        try location.confirm(item)
        guard current.role == role, current.subrole == subrole, current.name == name,
            current.identifier == identifier
        else { throw AppKitTestError(.stale, "The element changed during validation.") }
        return current
    }

    private static func isEnabled(_ item: any NSAccessibilityProtocol) -> Bool {
        let control = view(for: item) as? NSControl
        return item.isAccessibilityEnabled() && control?.isEnabled != false
            && control?.isAccessibilityEnabled() != false
    }

    func requireEnabled() throws {
        try location.requireWindowCheck()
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

    static func first(_ choices: String?...) -> String? {
        choices.compactMap { $0 }.first { !$0.isEmpty }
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
        guard let title = associatedTitle(of: item), let location = try owner(of: title, in: content) else {
            return nil
        }
        let name = try titleText(title, location: location)
        // An AXTitleUIElement can outlive its association or move to a
        // different window while its own accessibility getters run.
        guard associatedTitle(of: item) === title else {
            throw AppKitTestError(.stale, "The associated title changed during inspection.")
        }
        try location.confirm(title)
        return name
    }

    private static func titleText(_ title: any NSAccessibilityProtocol, location: Owner) throws -> String? {
        let attributes = AccessibilityAttributes(title)
        let readable = attributes.allowsValue
        if let name = try attributes.labelOrTitle() { return name }
        guard readable else { return nil }
        let cell = (title as? NSControl)?.cell
        let selector = #selector(NSAccessibilityProtocol.accessibilityRole)
        guard
            (permits(selector, on: title) && title.accessibilityRole() == .staticText)
                || cell.map({ permits(selector, on: $0) && $0.accessibilityRole() == .staticText }) == true
        else {
            return nil
        }
        if let value = try staticTextValue(of: title, location: location) { return value }
        // An explicit AXTitleUIElement association can expose the caption
        // through its own cell. Do not ask the same owner a second time.
        guard let cell, cell.controlView === title else { return nil }
        return try staticTextValue(of: cell, location: location, purpose: .linkedCell)
    }

    // An incorrect AXStaticText role must never promote editable text
    // into a name in snapshots or diagnostics.
    private static func staticTextValue(
        of item: any NSAccessibilityProtocol, location: Owner,
        purpose: AccessibilityAttributes.Purpose = .caption
    ) throws -> String? {
        let raw = try AccessibilityAttributes(item).readValue(for: purpose) {
            try location.confirm(item)
        }
        return first(raw as? String)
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
        let windowChecked: Bool

        @MainActor init(in root: NSView, view: NSView? = nil, windowChecked: Bool = true) {
            self.root = root
            self.view = view
            superview = view?.superview
            readOnly = view.map(Node.hasReadOnlyOwner) ?? false
            self.windowChecked = windowChecked
        }

        func requireWindowCheck() throws {
            guard windowChecked else {
                throw AppKitTestError(
                    .unsupported, "Link the outer virtual group to its native parent before activation.")
            }
        }

        @MainActor func confirm(
            _ item: any NSAccessibilityProtocol, listed: [ObjectIdentifier: Int] = [:]
        ) throws {
            guard let current = try Node.owner(of: item, in: root, listed: listed), view === current.view,
                superview === current.superview, readOnly == current.readOnly,
                windowChecked == current.windowChecked
            else {
                throw AppKitTestError(.stale, "An accessibility item's owner changed during inspection.")
            }
        }
    }

    // An explicit target can be a virtual element outside the queried tree.
    // Apply the same ownership checks before probing or sending its action.
    static func requireLocalTarget(_ target: NSAccessibilityElement, in window: NSWindow) throws {
        guard let root = window.contentView,
            let owner = try owner(of: target, in: root, explicitTarget: true)
        else {
            throw AppKitTestError(.isolation, "The accessibility target is outside the hosted content.")
        }
        try owner.requireWindowCheck()
    }

    // Inspect the chain through virtual groups to the native owner.
    private static func owner(
        of item: any NSAccessibilityProtocol, in root: NSView, explicitTarget: Bool = false,
        listed: [ObjectIdentifier: Int] = [:]
    ) throws -> Owner? {
        func contains(_ view: NSView) -> Bool {
            !view.isHiddenOrHasHiddenAncestor && (view === root || view.isDescendant(of: root))
        }
        if let view = view(for: item) { return contains(view) ? Owner(in: root, view: view) : nil }
        if item is NSCell { return nil }
        if let window = item as? NSWindow { return window === root.window ? Owner(in: root) : nil }
        guard let virtual = item as? NSAccessibilityElement else { return Owner(in: root) }
        var chain: [(item: NSAccessibilityElement, parent: AnyObject?)] = []
        var ancestors = Set<ObjectIdentifier>()
        var parent: AnyObject? = virtual
        while let child = parent as? NSAccessibilityElement {
            guard ancestors.count < 128, ancestors.insert(ObjectIdentifier(child)).inserted,
                permits(#selector(NSAccessibilityProtocol.accessibilityParent), on: child),
                permits(#selector(NSAccessibilityProtocol.accessibilityWindow), on: child)
            else {
                throw AppKitTestError(
                    .unsupported, "Cannot verify a virtual accessibility element's parent chain.")
            }
            parent = child.accessibilityParent() as AnyObject?
            chain.append((child, parent))
        }
        // AppKit can spin inside AXWindow on a nested element with an
        // unparented group, or a cycle through a cell or window. Only the
        // outermost getter is safe when the list is the only ownership link.
        let result: Owner
        if let parent {
            guard let native = try virtualContainer(parent, in: root) else { return nil }
            result = native
        } else {
            result = Owner(in: root, windowChecked: chain.count == 1)
        }
        func confirmChain() throws {
            // A window getter can redirect an earlier link or withdraw a
            // child's permission. Stop before asking AppKit to follow it.
            for link in chain {
                guard permits(#selector(NSAccessibilityProtocol.accessibilityParent), on: link.item),
                    link.item.accessibilityParent() as AnyObject? === link.parent
                else {
                    throw AppKitTestError(.stale, "A virtual element's parent changed during inspection.")
                }
                guard permits(#selector(NSAccessibilityProtocol.accessibilityWindow), on: link.item) else {
                    throw AppKitTestError(.unsupported, "Cannot verify a virtual element's window.")
                }
            }
            guard let terminal = parent as? any NSAccessibilityProtocol else { return }
            try result.confirm(terminal)
            // A cell can keep its controlView while its accessibility
            // parent moves outside the host. Recheck the native link too.
            if terminal is NSCell || terminal is NSWindow {
                guard try virtualContainer(terminal, in: root) != nil else {
                    throw AppKitTestError(
                        .stale, "The native accessibility container changed during inspection.")
                }
                try result.confirm(terminal)
            }
        }
        for link in chain.reversed() where result.windowChecked || link.parent == nil {
            // A listed ancestor gets its own window read in each traversal
            // pass. Unlisted groups, value reads and actions need the entire
            // path here. Never reuse an answer across passes or calls.
            if link.item !== virtual, listed[ObjectIdentifier(link.item)] != nil { continue }
            try confirmChain()
            if let reported = link.item.accessibilityWindow() {
                guard let window = reported as? NSWindow else {
                    throw AppKitTestError(.unsupported, "Cannot identify a virtual element's window.")
                }
                guard window === root.window else { return nil }
            } else if explicitTarget && link.parent == nil {
                throw AppKitTestError(
                    .unsupported, "Link a virtual action target to the hosted view or window.")
            }
        }
        try confirmChain()
        return result
    }

    // The inherited AXWindow getter stops at a view. With a cell or
    // window it can follow AXParent back into the virtual hierarchy.
    private static func virtualContainer(_ parent: AnyObject, in root: NSView) throws -> Owner? {
        func nativeParent(of item: any NSAccessibilityProtocol) throws -> Any? {
            guard permits(#selector(NSAccessibilityProtocol.accessibilityParent), on: item) else {
                throw AppKitTestError(.unsupported, "Cannot verify the native accessibility parent.")
            }
            return item.accessibilityParent()
        }
        guard let terminal = parent as? any NSAccessibilityProtocol,
            terminal is NSWindow || view(for: terminal) != nil
        else {
            throw AppKitTestError(.unsupported, "Cannot verify a virtual accessibility element's owner.")
        }
        guard let result = try owner(of: terminal, in: root) else { return nil }
        if terminal is NSView { return result }
        let next = terminal is NSCell ? try nativeParent(of: terminal) : terminal
        if let window = next as? NSWindow {
            guard window === root.window else { return nil }
            if let link = try nativeParent(of: window), !(link is NSApplication) {
                throw AppKitTestError(.unsupported, "Cannot verify the accessibility window's parent.")
            }
        } else if let container = next as? NSView {
            guard try owner(of: container, in: root) != nil else { return nil }
        } else if next != nil {
            throw AppKitTestError(.unsupported, "Cannot verify the cell's accessibility parent.")
        }
        return result
    }

    @MainActor
    struct Traversal {
        let nodes: [Node]
        let rootIsHidden: Bool
        let hasConflictingParents: Bool
        let readOnly: Set<ObjectIdentifier>

        func requiresVisibleActivation(_ node: Node) -> Bool {
            node.subrole == .incrementArrow || node.subrole == .decrementArrow
                || readOnly.contains(ObjectIdentifier(node.item))
        }

        // A visible, empty container is a valid search space. A hidden
        // fixture exposes no tree at all, even when its controls still exist.
        func requireReadableRoot() throws {
            guard !rootIsHidden else {
                throw AppKitTestError(
                    .unsupported,
                    "Cannot verify absence or completeness while the hosted root view is hidden.")
            }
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
            return Traversal(nodes: [], rootIsHidden: true, hasConflictingParents: false, readOnly: [])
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
                guard let owner = try owner(of: item, in: root, listed: seen) else { continue }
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
            try entry.owner.confirm(entry.item, listed: seen)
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
        return Traversal(
            nodes: nodes, rootIsHidden: false, hasConflictingParents: conflict, readOnly: readOnly)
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
