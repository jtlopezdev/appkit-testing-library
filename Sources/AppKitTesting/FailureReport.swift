// SPDX-FileCopyrightText: 2026 AppKitTesting contributors
// SPDX-License-Identifier: MPL-2.0

import AppKit

extension AppKitHost {
    func remember(_ action: StaticString) {
        if recentActions.count == 12 { recentActions.removeFirst() }
        recentActions.append(action)
    }

    /// A best-effort diagnostic snapshot. Omits names, identifiers, values,
    /// custom role strings, typed keys and action arguments. Includes the last
    /// twelve attempted library interactions, even if delivery failed.
    public func failureReport() throws -> String {
        try checkedObservation {
            let root = try context().root
            var lines = ["Recent attempts: " + recentActions.map { $0.description }.joined(separator: ", ")]
            var focus: [String] = []
            @MainActor func append(_ nodes: [Node], depth: Int) {
                for node in nodes {
                    let role = node.diagnosticRole
                    let focused = node.focused
                    var row = String(repeating: "  ", count: depth) + role
                    row += " enabled=\(node.enabled) focused=\(focused)"
                    if let editable = node.editable { row += " editable=\(editable)" }
                    if let view = node.view, view.window === root.window,
                        view === root || view.isDescendant(of: root)
                    {
                        let region = ViewRegion(view, in: root)
                        row += " frame=\(region.frame) visible=\(region.visible)"
                        if focused { focus.append(role) }
                    }
                    if node.omittedChildren > 0 { row += " omitted=\(node.omittedChildren)" }
                    lines.append(row)
                    append(node.children, depth: depth + 1)
                }
            }
            lines.append("Accessibility hierarchy (redacted, host points)")
            append(try nodes(), depth: 0)
            lines.insert(
                "Actual focus: " + (focus.isEmpty ? "none exposed" : focus.joined(separator: ", ")), at: 0)
            return lines.joined(separator: "\n")
        }
    }
}

extension Node {
    fileprivate var diagnosticRole: String {
        if role == .textField && subrole == .searchField {
            return NSAccessibility.Subrole.searchField.rawValue
        }
        if role == .button && subrole == .switch { return NSAccessibility.Subrole.switch.rawValue }
        let known: [NSAccessibility.Role] = [
            .button, .checkBox, .radioButton, .textField, .textArea, .staticText,
            .group, .image, .table, .row, .cell, .column, .outline, .scrollArea, .slider,
            .popUpButton, .comboBox, .list, .link, .incrementor, .splitGroup,
        ]
        return known.contains(role) ? role.rawValue : "<other>"
    }
}
