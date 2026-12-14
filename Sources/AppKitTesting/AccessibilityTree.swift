import AppKit

/// A serializable view of an accessibility node. It omits editable values.
public struct AccessibilitySnapshot: Codable, Equatable, Sendable {
    public let role: String
    public let name: String?
    public let identifier: String?
    public let isEnabled: Bool
    public let children: [Self]

    func lines(depth: Int = 0) -> [String] {
        var line = String(repeating: "  ", count: depth) + role
        line += " " + (name?.debugDescription ?? "<unnamed>")
        if let identifier { line += " id=" + identifier.debugDescription }
        if !isEnabled { line += " [disabled]" }
        return [line] + children.flatMap { $0.lines(depth: depth + 1) }
    }
}

@MainActor
struct Node {
    let item: any NSAccessibilityProtocol
    let role: NSAccessibility.Role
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
    }

    var snapshot: AccessibilitySnapshot {
        AccessibilitySnapshot(
            role: role.rawValue, name: name, identifier: identifier,
            isEnabled: enabled, children: children.map(\.snapshot))
    }

    private init(_ item: any NSAccessibilityProtocol, children: [Node]) {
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
                guard let item = object as? any NSAccessibilityProtocol,
                    seen.insert(ObjectIdentifier(item)).inserted
                else { continue }
                if let view = view(for: item) {
                    guard !view.isHiddenOrHasHiddenAncestor,
                        view === root || view.isDescendant(of: root)
                    else { continue }
                }
                let children = try visit(item.accessibilityChildren() ?? [], depth: depth + 1)
                if item.isAccessibilityElement() {
                    nodes.append(Node(item, children: children))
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
