import AppKit

/// A match in an AppKit accessibility tree.
@MainActor
public struct Element {
    public let role: NSAccessibility.Role
    public let name: String?
    public let isEnabled: Bool
    public let identifier: String?

    init(node: Node) {
        role = node.role
        name = node.name
        isEnabled = node.enabled
        identifier = node.identifier
    }
}

extension AppKitHost {
    /// Returns exactly one accessible element. Throws for zero or multiple matches.
    public func getByRole(_ role: NSAccessibility.Role, name: String? = nil) throws -> Element {
        guard let match = try queryByRole(role, name: name) else {
            throw AppKitTestError(.missing, "No matching \(role.rawValue) \(name ?? "").")
        }
        return match
    }

    /// Returns nil for no match. Multiple matches always throw.
    public func queryByRole(_ role: NSAccessibility.Role, name: String? = nil) throws -> Element? {
        let matches = try nodes().filter { $0.role == role && (name == nil || $0.name == name) }
        guard matches.count < 2 else {
            throw AppKitTestError(.ambiguous, "Matched \(matches.count) elements.")
        }
        return matches.first.map(Element.init)
    }
}

@MainActor
struct Node {
    let role: NSAccessibility.Role
    let name: String?
    let enabled: Bool
    let identifier: String?

    init(_ item: any NSAccessibilityProtocol) {
        let control = (item as? NSCell)?.controlView
        role = item.accessibilityRole() ?? .unknown
        name = [control?.accessibilityLabel(), item.accessibilityLabel(), item.accessibilityTitle(),
                role == .staticText ? item.accessibilityValue() as? String : nil]
            .compactMap { $0 }.first { !$0.isEmpty }
        identifier = [control?.accessibilityIdentifier(), item.accessibilityIdentifier()]
            .compactMap { $0 }.first { !$0.isEmpty }
        enabled = item.isAccessibilityEnabled()
    }

    static func tree(_ root: NSView) -> [Node] {
        NSAccessibility.unignoredChildren(from: [root])
            .compactMap { ($0 as? any NSAccessibilityProtocol).map(Node.init) }
    }
}
