import AppKit

/// A serializable view of an accessibility node. It omits editable values.
public struct AccessibilitySnapshot: Codable, Equatable, Sendable {
    public let role: String
    public let subrole: String?
    public let isEditable: Bool?
    /// Search field accessories unavailable through the public in-process protocol.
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
        if omittedChildren > 0 { line += " [\(omittedChildren) unsupported accessories]" }
        return [line] + children.flatMap { $0.lines(depth: depth + 1) }
    }
}

@MainActor
struct Node {
    let item: any NSAccessibilityProtocol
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

    private static func canReadValue(_ item: any NSAccessibilityProtocol) -> Bool {
        !(view(for: item) is NSSecureTextField)
            && item.accessibilitySubrole() != .secureTextField
            && item.isAccessibilitySelectorAllowed(#selector(NSAccessibilityProtocol.accessibilityValue))
            && view(for: item)?.isAccessibilitySelectorAllowed(
                #selector(NSAccessibilityProtocol.accessibilityValue)) != false
    }

    var snapshot: AccessibilitySnapshot {
        AccessibilitySnapshot(
            role: role.rawValue, subrole: subrole?.rawValue, isEditable: editable,
            omittedChildren: omittedChildren, name: name, identifier: identifier,
            isEnabled: enabled, children: children.map(\.snapshot))
    }

    private init(_ item: any NSAccessibilityProtocol, children: [Node], omitted: Int) {
        omittedChildren = omitted
        subrole = item.accessibilitySubrole()
        self.item = item
        self.children = children
        let view = Self.view(for: item)
        role = item.accessibilityRole() ?? .unknown
        name =
            Self.first(view?.accessibilityLabel(), item.accessibilityLabel(), item.accessibilityTitle())
            ?? Self.titleOf(view?.accessibilityTitleUIElement() ?? item.accessibilityTitleUIElement())
            ?? (role == .staticText && Self.canReadValue(item)
                ? Self.first(item.accessibilityValue() as? String) : nil)
        identifier = Self.first(view?.accessibilityIdentifier(), item.accessibilityIdentifier())
        enabled = item.isAccessibilityEnabled() && (view as? NSControl)?.isEnabled != false
    }

    private static func first(_ choices: String?...) -> String? {
        choices.compactMap { $0 }.first { !$0.isEmpty }
    }

    private static func titleOf(_ title: Any?) -> String? {
        guard let title = title as? any NSAccessibilityProtocol else { return nil }
        if let name = first(title.accessibilityLabel(), title.accessibilityTitle()) { return name }
        let cell = (title as? NSControl)?.cell
        guard title.accessibilityRole() == .staticText || cell?.accessibilityRole() == .staticText else {
            return nil
        }
        if canReadValue(title), let value = first(title.accessibilityValue() as? String) { return value }
        guard let cell, canReadValue(cell) else { return nil }
        return first(cell.accessibilityValue() as? String)
    }

    static func tree(_ root: NSView) throws -> [Node] {
        guard !root.isHiddenOrHasHiddenAncestor else { return [] }
        var seen = Set<ObjectIdentifier>()
        func visit(_ objects: [Any], depth: Int) throws -> [Node] {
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
                guard seen.insert(ObjectIdentifier(item)).inserted else { continue }
                if let view = view(for: item) {
                    guard !view.isHiddenOrHasHiddenAncestor,
                        view === root || view.isDescendant(of: root)
                    else { continue }
                }
                let exposed = item.accessibilityChildren() ?? []
                // NSSearchField can return private proxies for its accessories. The
                // text field itself remains testable with public AppKit APIs.
                let readable =
                    item is NSSearchFieldCell
                    ? exposed.filter { $0 is any NSAccessibilityProtocol } : exposed
                let children = try visit(readable, depth: depth + 1)
                if item.isAccessibilityElement() {
                    nodes.append(Node(item, children: children, omitted: exposed.count - readable.count))
                } else {
                    nodes.append(contentsOf: children)
                }
            }
            return nodes
        }
        return try visit([root], depth: 0)
    }
}

@MainActor
extension Array where Element == Node {
    var flattened: [Node] { flatMap { [$0] + $0.children.flattened } }

    var descriptionTree: String {
        let lines = flatMap { $0.snapshot.lines() }
        return lines.isEmpty ? "<empty accessibility tree>" : lines.joined(separator: "\n")
    }
}
