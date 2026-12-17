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
    /// Supply an element to put its current state or lookup failure first.
    /// Numbers identify rows only within this report.
    public func failureReport(for target: Element? = nil) throws -> String {
        try checkedObservation {
            let root = try context().root
            let tree = try traversal()
            var subject: Node?
            var targetLine: String?
            if let target {
                do {
                    subject = try target.resolve(in: self, traversal: tree)
                } catch let error as AppKitTestError {
                    targetLine = error.reason.rawValue
                }
            }
            var lines = ["Recent attempts: " + recentActions.map { $0.description }.joined(separator: ", ")]
            var focus: [String] = []
            var index = 0
            @MainActor func append(_ nodes: [Node], depth: Int) {
                for node in nodes {
                    index += 1
                    let role = "\(node.diagnosticRole) #\(index)"
                    let focused = node.focused
                    if focused { focus.append(role) }
                    var row = role
                    row += " enabled=\(node.enabled) focused=\(focused)"
                    if let editable = node.editable { row += " editable=\(editable)" }
                    if let view = node.view, view.window === root.window,
                        view === root || view.isDescendant(of: root)
                    {
                        let region = ViewRegion(view, in: root)
                        row += " frame=\(region.frame) visible=\(region.visible)"
                    }
                    if node.omittedChildren > 0 { row += " omitted=\(node.omittedChildren)" }
                    if subject?.item === node.item { targetLine = row }
                    lines.append(String(repeating: "  ", count: depth) + row)
                    append(node.children, depth: depth + 1)
                }
            }
            lines.append("Accessibility hierarchy (redacted, host points)")
            append(tree.nodes, depth: 0)
            if let targetLine { lines.insert("Target: " + targetLine, at: 0) }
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
