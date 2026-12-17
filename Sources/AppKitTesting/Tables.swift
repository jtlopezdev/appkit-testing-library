// SPDX-FileCopyrightText: 2026 AppKitTesting contributors
// SPDX-License-Identifier: MPL-2.0

import AppKit

extension Element {
    /// A read-only comparison of table accessibility and native selection. A mismatch
    /// is evidence for the caller to assert, never repaired by the harness.
    public struct TableSnapshot: Equatable, Sendable {
        /// Count and indexes in AXRows order. An index match alone does not
        /// establish that AX and the native table refer to the same record.
        public let axRowCount: Int
        /// Selection reported by accessibility in AXRows order, independent of the native table.
        public let axSelectedRowIndexes: IndexSet
        /// AppKit's data-source count and native selection, independent of AX.
        public let nativeRowCount: Int
        /// Native selected indexes, including selected rows outside the viewport.
        public let nativeSelectedRowIndexes: IndexSet
        /// Only currently mounted row views intersecting the viewport. A clipped
        /// table can have no visible rows while a record is still selected.
        public let visibleRows: [Row]

        var summary: String {
            func selection(_ indexes: IndexSet) -> String {
                let prefix = Array(indexes.prefix(10))
                return "\(prefix)" + (indexes.count > 10 ? "…" : "")
            }
            return "AX \(axRowCount) rows, selected \(selection(axSelectedRowIndexes)), "
                + "native \(nativeRowCount) rows, selected \(selection(nativeSelectedRowIndexes))"
        }

        /// A mounted native row captured with its visible contents during one table read.
        public struct Row: Equatable, Sendable {
            /// Zero-based index reported by the native table.
            public let index: Int
            /// Whether the visible table rectangle contained the entire native row rectangle.
            public let isFullyVisible: Bool
            /// Accessible descendants of the mounted row view. This does not
            /// assert that an external AX client sees the same hierarchy.
            public let contents: [AccessibilitySnapshot]

            /// Accessible names of static text elements in this mounted row.
            public var staticTexts: [String] {
                func collect(_ node: AccessibilitySnapshot) -> [String] {
                    let local =
                        node.role == .staticText ? [node.name].compactMap { $0 } : []
                    return local + node.children.flatMap(collect)
                }
                return contents.flatMap(collect)
            }
        }
    }

    /// Reads a view-based NSTableView without scrolling it or creating offscreen
    /// cells. Selection comes from accessibility, even if the native view disagrees.
    /// Reads mounted contents twice and compares AX rows and selection across
    /// the read. Observed changes throw `.stale`. Stable AX/native disagreements
    /// stay visible. This is a consistency check, not an atomic snapshot.
    /// Each access rechecks the live tree. Bind the result to reuse one reading.
    public var tableSnapshot: TableSnapshot {
        get throws {
            let (_, node) = try live()
            guard let table = node.item as? NSTableView, atLookup.role == .table || atLookup.role == .outline
            else {
                throw AppKitTestError(.unsupported, "tableSnapshot needs a native table or outline view.")
            }
            // Reloading a short list can leave the viewport unchanged and every
            // row unmounted in an unordered window. Let AppKit lay out that
            // viewport. Never request a new cell or scroll to find a row.
            var viewport = try TableViewport(table)
            if try viewport.indexes.contains(where: { try viewport.view(at: $0, in: table) == nil }) {
                table.needsLayout = true
                table.layoutSubtreeIfNeeded()
                _ = try live()
                viewport = try TableViewport(table)
            }
            let observation = try TableSnapshot(reading: table, viewport: viewport)
            // Reading AX rows or a mounted cell may run app code that removes,
            // hides or replaces the table. Keep the original scope authoritative.
            _ = try live()
            try viewport.requireUnchanged(in: table)
            return observation
        }
    }
}

/// Row and cell access can run data source, accessibility or layout callbacks.
/// After a reload an old index can raise an uncaught NSTableViewException,
/// even when makeIfNecessary is false. Validate before each indexed read.
@MainActor
private struct TableViewport {
    let count: Int
    let selected: IndexSet
    let rect: NSRect
    let indexes: Range<Int>

    init(_ table: NSTableView) throws {
        count = table.numberOfRows
        selected = table.selectedRowIndexes
        // The first rows(in:) after filtering can clamp a scroll position
        // beyond the new end. Resolve the final viewport before reading a
        // single cell. Any subsequent change invalidates the observation.
        let proposed = table.visibleRect
        let initial = table.rows(in: proposed)
        rect = table.visibleRect
        let range = proposed == rect ? initial : table.rows(in: rect)
        if range.location == NSNotFound && range.length == 0 {
            indexes = 0..<0
        } else {
            guard range.location >= 0, range.location <= count,
                range.length >= 0, range.length <= count - range.location
            else {
                throw AppKitTestError(.rejected, "AppKit returned a range outside the table's rows.")
            }
            indexes = range.location..<NSMaxRange(range)
        }
        try requireUnchanged(in: table)
    }

    func requireUnchanged(in table: NSTableView) throws {
        guard table.selectedRowIndexes == selected else {
            throw AppKitTestError(.stale, "The table selection changed while reading rows.")
        }
        guard table.visibleRect == rect else {
            throw AppKitTestError(
                .stale, "The viewport changed from \(rect) to \(table.visibleRect) while reading rows.")
        }
        guard table.numberOfRows == count else {
            throw AppKitTestError(
                .stale,
                "The table row count changed from \(count) to \(table.numberOfRows) while reading rows.")
        }
    }

    func view(at index: Int, in table: NSTableView) throws -> NSTableRowView? {
        try requireUnchanged(in: table)
        return table.rowView(atRow: index, makeIfNecessary: false)
    }
}

extension Element.TableSnapshot {
    @MainActor
    private static func accessibilityState(_ table: NSTableView) throws -> (rows: NSArray, selected: NSArray)
    {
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
        return (rows, selected)
    }

    @MainActor
    fileprivate init(reading table: NSTableView, viewport: TableViewport) throws {
        let (rows, selected) = try Self.accessibilityState(table)
        // Equal row proxies in the two arrays can be distinct objects.
        // Index by public NSObject equality rather than pointer identity.
        var positions: [NSObject: Int] = [:]
        positions.reserveCapacity(rows.count)
        for (index, entry) in rows.enumerated() {
            guard let row = entry as? NSObject, positions.updateValue(index, forKey: row) == nil else {
                throw AppKitTestError(.rejected, "AXRows does not identify each row uniquely.")
            }
        }
        func selection(_ entries: NSArray) throws -> IndexSet {
            var indexes = IndexSet()
            for entry in entries {
                guard let row = entry as? NSObject, let index = positions[row], !indexes.contains(index)
                else {
                    throw AppKitTestError(.rejected, "AXSelectedRows contains an unknown or repeated row.")
                }
                indexes.insert(index)
            }
            return indexes
        }
        axRowCount = rows.count
        axSelectedRowIndexes = try selection(selected)
        nativeRowCount = viewport.count
        nativeSelectedRowIndexes = viewport.selected
        visibleRows = try viewport.mountedRows(in: table)

        // A later cell can refresh the earlier ones in place. Read only the
        // viewport again and reuse the AX index instead of rebuilding it.
        let confirmed = try viewport.mountedRows(in: table)
        let final = try Self.accessibilityState(table)
        guard confirmed == visibleRows, rows.isEqual(final.rows),
            try selection(final.selected) == axSelectedRowIndexes
        else {
            throw AppKitTestError(
                .stale, "Table contents or accessibility selection changed during the read.")
        }
    }
}

extension TableViewport {
    func mountedRows(in table: NSTableView) throws -> [Element.TableSnapshot.Row] {
        try indexes.compactMap { index in
            guard let view = try self.view(at: index, in: table),
                !view.isHiddenOrHasHiddenAncestor
            else { return nil }
            let contents = try Node.tree(view).nodes.map { try $0.snapshot() }
            guard try self.view(at: index, in: table) === view, !view.isHiddenOrHasHiddenAncestor else {
                throw AppKitTestError(.stale, "A mounted table row changed while it was being read.")
            }
            try requireUnchanged(in: table)
            return Element.TableSnapshot.Row(
                index: index, isFullyVisible: rect.contains(table.rect(ofRow: index)),
                contents: contents)
        }
    }
}
