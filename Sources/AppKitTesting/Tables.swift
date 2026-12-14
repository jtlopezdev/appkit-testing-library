// SPDX-FileCopyrightText: 2026 AppKitTesting contributors
// SPDX-License-Identifier: MPL-2.0

import AppKit

/// A read-only comparison of table accessibility and native selection. A mismatch
/// is evidence for the caller to assert, never repaired by the harness.
public struct TableSnapshot: Equatable, Sendable {
    /// Count and indexes in AXRows order. An index match alone does not
    /// establish that AX and the native table refer to the same record.
    public let axRowCount: Int
    public let axSelectedRowIndexes: IndexSet
    /// AppKit's data-source count and native selection, independent of AX.
    public let nativeRowCount: Int
    public let nativeSelectedRowIndexes: IndexSet
    /// Only currently mounted row views intersecting the viewport.
    public let visibleRows: [Row]

    var summary: String {
        func selection(_ indexes: IndexSet) -> String {
            let prefix = Array(indexes.prefix(10))
            return "\(prefix)" + (indexes.count > 10 ? "…" : "")
        }
        return "AX \(axRowCount) rows, selected \(selection(axSelectedRowIndexes)), "
            + "native \(nativeRowCount) rows, selected \(selection(nativeSelectedRowIndexes))"
    }

    public struct Row: Equatable, Sendable {
        /// Zero-based index reported by the native table.
        public let index: Int
        public let isFullyVisible: Bool
        /// Accessible descendants of the mounted row view. This does not
        /// assert that an external AX client sees the same hierarchy.
        public let contents: [AccessibilitySnapshot]

        /// Accessible names of static text elements in this mounted row.
        public var staticTexts: [String] {
            func collect(_ node: AccessibilitySnapshot) -> [String] {
                let local =
                    node.role == NSAccessibility.Role.staticText.rawValue ? [node.name].compactMap { $0 } : []
                return local + node.children.flatMap(collect)
            }
            return contents.flatMap(collect)
        }
    }
}

extension Element {
    /// Reads a view-based NSTableView without scrolling it or creating offscreen
    /// cells. Selection comes from accessibility, even if the native view disagrees.
    public func tableSnapshot() throws -> TableSnapshot {
        let (_, node) = try live()
        guard let table = node.item as? NSTableView, role == .table || role == .outline else {
            throw AppKitTestError(.unsupported, "tableSnapshot() needs a native table or outline view.")
        }
        // Reloading a short list can leave the viewport unchanged and every
        // row unmounted in an unordered window. Let AppKit lay out that
        // viewport. Never request a new cell or scroll to find a row.
        let range = table.rows(in: table.visibleRect)
        if range.location != NSNotFound, range.length > 0,
            (range.location..<NSMaxRange(range)).contains(where: {
                table.rowView(atRow: $0, makeIfNecessary: false) == nil
            })
        {
            table.needsLayout = true
            table.layoutSubtreeIfNeeded()
            _ = try live()
        }
        let observation = try TableSnapshot(reading: table)
        // Reading AX rows or a mounted cell may run app code that removes,
        // hides or replaces the table. Keep the original scope authoritative.
        _ = try live()
        return observation
    }
}

extension TableSnapshot {
    @MainActor
    fileprivate init(reading table: NSTableView) throws {
        // AppKit can vend row proxies that do not conform to NSAccessibilityRow
        // at runtime. Avoid bridging individual entries to that Swift type.
        guard table.isAccessibilitySelectorAllowed(#selector(NSAccessibilityProtocol.accessibilityRows)),
            table.isAccessibilitySelectorAllowed(
                #selector(NSAccessibilityProtocol.accessibilitySelectedRows)),
            let rows = table.accessibilityRows() as NSArray?,
            let selected = table.accessibilitySelectedRows() as NSArray?
        else {
            throw AppKitTestError(.unsupported, "The table does not expose AXRows and AXSelectedRows.")
        }
        // Equal row proxies in the two arrays can be distinct objects.
        // Index by public NSObject equality rather than pointer identity.
        var positions: [NSObject: Int] = [:]
        for (index, entry) in rows.enumerated() {
            guard let row = entry as? NSObject, positions.updateValue(index, forKey: row) == nil else {
                throw AppKitTestError(.rejected, "AXRows does not identify each row uniquely.")
            }
        }
        var indexes = IndexSet()
        for entry in selected {
            guard let row = entry as? NSObject, let index = positions[row], !indexes.contains(index) else {
                throw AppKitTestError(.rejected, "AXSelectedRows contains an unknown or repeated row.")
            }
            indexes.insert(index)
        }
        axRowCount = rows.count
        axSelectedRowIndexes = indexes
        nativeRowCount = table.numberOfRows
        nativeSelectedRowIndexes = table.selectedRowIndexes
        let visible = table.visibleRect
        let range = table.rows(in: visible)
        guard range.location != NSNotFound, range.length > 0 else {
            visibleRows = []
            return
        }
        visibleRows = try (range.location..<NSMaxRange(range)).compactMap { index in
            guard let view = table.rowView(atRow: index, makeIfNecessary: false),
                !view.isHiddenOrHasHiddenAncestor
            else { return nil }
            return Row(
                index: index, isFullyVisible: visible.contains(table.rect(ofRow: index)),
                contents: try Node.tree(view).nodes.map(\.snapshot))
        }
    }
}
