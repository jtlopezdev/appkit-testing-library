// SPDX-FileCopyrightText: 2026 AppKitTesting contributors
// SPDX-License-Identifier: MPL-2.0

import AppKit

/// A match or nearby alternative from the same traversal that failed. No
/// editable values, object addresses, selection text or live handles are stored.
public struct QueryCandidate: Equatable, Codable, Sendable {
    /// Nearest named or identified ancestors in outer-to-inner order.
    /// Empty when the hierarchy has cycles or conflicting parent links.
    public let path: [String]
    // Store the underlying strings so Codable also preserves custom AppKit roles.
    let rawRole: String
    let rawSubrole: String?
    private enum CodingKeys: String, CodingKey {
        case rawRole = "role"
        case rawSubrole = "subrole"
        case path, name, identifier, isEnabled, isEditable, isFocused, checkState, suggestedQuery
    }

    /// The accessibility role, such as `.button`.
    public var role: NSAccessibility.Role { .init(rawValue: rawRole) }
    /// The role refinement, if exposed, such as `.searchField`.
    public var subrole: NSAccessibility.Subrole? { rawSubrole.map { .init(rawValue: $0) } }
    /// The accessible name used for matching. Editable text is excluded.
    public let name: String?
    /// An optional accessibility identifier. Multiple elements can share it.
    public let identifier: String?
    /// The enabled state at lookup. An editable text view can report false.
    public let isEnabled: Bool
    /// Whether the native field or text view accepts edits. Nil for other elements.
    public let isEditable: Bool?
    /// Whether the view or its active field editor held keyboard focus at lookup.
    public let isFocused: Bool
    /// The reported state of a checkbox, switch or radio button, if available.
    public let checkState: CheckState?
    /// A unique refinement for a duplicate, checked against the same traversal.
    /// A distinguishing subrole takes precedence over a new identifier.
    /// No code is proposed for a missing control, an indistinguishable
    /// duplicate or an unverified scope.
    public let suggestedQuery: String?

    fileprivate var line: String {
        var label = rawRole
        if let subrole = rawSubrole { label += " (\(subrole))" }
        label += " " + (name?.debugDescription ?? "<unnamed>")
        if let identifier { label += " id=" + identifier.debugDescription }
        if !isEnabled { label += " [disabled]" }
        if isFocused { label += " [focused]" }
        if let checkState { label += " [" + checkState.rawValue + "]" }
        let full = (path + [label]).joined(separator: " / ")
        let text = full.count > 216 ? "…" + full.suffix(215) : full
        return "  " + text + (suggestedQuery.map { "\n    " + $0 } ?? "")
    }
}

extension Query {
    func unexpected(_ nodes: [Node], tree: Node.Traversal) throws -> AppKitTestError {
        let candidates = try candidates(for: nodes, tree: tree, suggesting: false)
        let heading = "Expected no matches for \(description), found \(nodes.count)."
        let lines = [heading] + candidates.map(\.line)
        return AppKitTestError(.unexpectedMatch, lines.joined(separator: "\n"), candidates: candidates)
    }

    func unnamed(_ nodes: [Node], tree: Node.Traversal) throws -> AppKitTestError {
        let candidates = try candidates(for: nodes, tree: tree, suggesting: false)
        let heading = "Missing accessible names on \(nodes.count) matches for \(description)."
        let lines = [heading] + candidates.map(\.line)
        return AppKitTestError(.unlabeled, lines.joined(separator: "\n"), candidates: candidates)
    }

    private func candidates(for nodes: [Node], tree: Node.Traversal, suggesting: Bool) throws
        -> [QueryCandidate]
    {
        let all = tree.nodes.flattened
        return try nodes.prefix(5).map { node in
            // A flat lookup can still identify a control when more than one
            // group claims it. A scoped lookup requires an actual tree.
            let parents = tree.hasConflictingParents ? [] : (tree.nodes.ancestors(of: node) ?? [])
            let path = parents.filter { $0.name != nil || $0.identifier != nil }.suffix(3).map {
                Pattern(role: $0.role, subrole: $0.subrole, name: $0.name, identifier: $0.identifier)
                    .description
            }
            let code = suggesting ? refinement(for: node, ancestors: parents, all: all) : nil
            return QueryCandidate(
                path: path, rawRole: node.role.rawValue, rawSubrole: node.subrole?.rawValue,
                name: node.name, identifier: node.identifier, isEnabled: node.enabled,
                isEditable: node.editable, isFocused: node.focused, checkState: try node.checkState(),
                suggestedQuery: code.flatMap { $0.count <= 240 ? $0 : nil })
        }
    }

    func failure(_ found: [Node], within roots: [Node], tree: Node.Traversal) throws -> AppKitTestError {
        let missing = found.isEmpty
        let nodes = missing ? alternatives(roots.flattened) : found
        let candidates = try candidates(for: nodes, tree: tree, suggesting: !missing)
        let heading =
            missing
            ? "No match for \(description)."
            : "Found \(found.count) matches for \(description). Use within or an identifier."
        var lines = [heading]
        if !candidates.isEmpty {
            lines.append(missing ? "Nearby controls" : "Matching controls")
            lines += candidates.map(\.line)
        }
        lines.append(try roots.diagnosticTree())
        return AppKitTestError(
            missing ? .missing : .ambiguous, lines.joined(separator: "\n"), candidates: candidates)
    }

    private func alternatives(_ nodes: [Node]) -> [Node] {
        let named = nodes.filter { pattern.name != nil && $0.name == pattern.name }
        let byRole = nodes.filter {
            $0.role == pattern.role && (pattern.name == nil || $0.name != pattern.name)
        }
        guard let name = pattern.name else { return byRole }
        return named
            + byRole.sorted {
                ($0.name?.commonPrefix(with: name).count ?? 0)
                    > ($1.name?.commonPrefix(with: name).count ?? 0)
            }
    }

    private func refinement(for node: Node, ancestors: [Node], all: [Node]) -> String? {
        guard scope == nil, children.isEmpty, descendants.isEmpty, !requiresTableChildren else { return nil }
        let byName = Pattern(
            role: node.role, subrole: pattern.subrole, name: node.name, identifier: pattern.identifier)
        if all.filter(byName.accepts).count == 1 { return "try " + byName.source() }
        if pattern.subrole == nil, let subrole = node.subrole {
            let refined = Pattern(
                role: node.role, subrole: subrole, name: node.name, identifier: pattern.identifier)
            if all.filter(refined.accepts).count == 1 { return "try " + refined.source() }
        }
        if let id = node.identifier {
            let refined = Pattern(role: node.role, subrole: pattern.subrole, name: node.name, identifier: id)
            if all.filter(refined.accepts).count == 1 { return "try " + refined.source() }
        }
        for group in ancestors.reversed() where group.role == .group && group.omittedChildren == 0 {
            guard let name = group.name else { continue }
            let parent = Pattern(role: .group, subrole: nil, name: name, identifier: nil)
            if all.filter(parent.accepts).count == 1,
                group.children.flattened.filter(byName.accepts).count == 1
            {
                return "try " + byName.source(within: parent.source())
            }
        }
        return nil
    }
}

extension Pattern {
    fileprivate func source(within group: String? = nil) -> String {
        let symbol: String =
            switch role {
            case .button: ".button"
            case .checkBox: ".checkBox"
            case .radioButton: ".radioButton"
            case .group: ".group"
            case .textArea: ".textArea"
            case .textField: ".textField"
            case .staticText: ".staticText"
            case .table: ".table"
            default: ".init(rawValue: \(role.rawValue.debugDescription))"
            }
        var arguments = [symbol]
        if let name { arguments.append("name: " + name.debugDescription) }
        if subrole == .switch {
            arguments.append("subrole: .switch")
        } else if let subrole {
            arguments.append("subrole: .init(rawValue: \(subrole.rawValue.debugDescription))")
        }
        if let identifier { arguments.append("identifier: " + identifier.debugDescription) }
        if let group { arguments.append("within: " + group) }
        return "host.byRole(" + arguments.joined(separator: ", ") + ").exactlyOne()"
    }
}

@MainActor
extension Array where Element == Node {
    fileprivate func ancestors(of node: Node) -> [Node]? {
        for parent in self {
            if parent.item === node.item { return [] }
            if let path = parent.children.ancestors(of: node) { return [parent] + path }
        }
        return nil
    }
}
