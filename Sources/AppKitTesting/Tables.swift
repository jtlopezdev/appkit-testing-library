import AppKit

/// A read-only comparison of table accessibility and native selection. A mismatch
/// is evidence for the caller to assert, never repaired by the harness.
public struct TableSnapshot: Equatable, Sendable {
    /// Count and indexes obtained from AXRows and AXSelectedRows.
    public let rowCount: Int
    public let selectedRows: IndexSet
    /// AppKit's data-source count and native selection, independent of AX.
    public let nativeRowCount: Int
    public let nativeSelectedRows: IndexSet
    /// Only currently mounted row views intersecting the viewport.
    public let visibleRows: [Row]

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
        let (host, node) = try live()
        guard let table = node.item as? NSTableView, role == .table || role == .outline else {
            throw AppKitTestError(.unsupported, "tableSnapshot() needs a native table or outline view.")
        }
        let observation = try TableSnapshot(reading: table)
        try host.checkIsolation()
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
        var indexes = IndexSet()
        for entry in selected {
            let index = rows.index(of: entry)
            guard index != NSNotFound, !indexes.contains(index) else {
                throw AppKitTestError(.rejected, "AXSelectedRows contains an unknown or repeated row.")
            }
            indexes.insert(index)
        }
        rowCount = rows.count
        selectedRows = indexes
        nativeRowCount = table.numberOfRows
        nativeSelectedRows = table.selectedRowIndexes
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
                contents: try Node.tree(view).map(\.snapshot))
        }
    }
}
