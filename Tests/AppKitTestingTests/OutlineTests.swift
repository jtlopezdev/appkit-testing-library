import AppKit
import AppKitTesting
import Testing

@MainActor
struct OutlineTests {
    @Test(arguments: [false, true])
    func expansionMovesToAChildAndBackThroughTheNativeResponder(rightToLeft: Bool) throws {
        let tree = FolderTree()
        // Changing direction after loading the rows can clear the selection.
        tree.outline.userInterfaceLayoutDirection = rightToLeft ? .rightToLeft : .leftToRight
        let host = try AppKitHost(tree)
        defer { host.close() }
        let list = try host.byRole(.outline, name: "Folders").exactlyOne()
        try list.requestFirstResponder()
        func check(_ expanded: Bool, _ selection: Int, _ item: NSString) throws {
            let state = try list.tableSnapshot()
            let names = expanded ? ["Work", "Drafts", "Notes", "Drafts"] : ["Work", "Drafts"]
            #expect(state.axRowCount == names.count)
            #expect(state.nativeRowCount == names.count)
            #expect(state.visibleRows.flatMap(\.staticTexts) == names)
            #expect(state.axSelectedRowIndexes == IndexSet(integer: selection))
            #expect(state.nativeSelectedRowIndexes == IndexSet(integer: selection))
            #expect(tree.outline.isItemExpanded(tree.rows[0]) == expanded)
            #expect(tree.outline.item(atRow: selection) as? NSString === item)
            #expect(try list.hasFocusNow())
        }
        try check(false, 0, tree.rows[0])
        let collapse: Key = rightToLeft ? .rightArrow : .leftArrow
        try host.pressKey(rightToLeft ? .leftArrow : .rightArrow)
        try check(true, 0, tree.rows[0])
        try host.pressKey(.downArrow)
        try check(true, 1, tree.rows[1])
        try host.pressKey(collapse)
        try check(true, 0, tree.rows[0])
        try host.pressKey(collapse)
        try check(false, 0, tree.rows[0])
        try host.pressKey(.downArrow)
        try check(false, 1, tree.rows[3])
        try host.checkIsolation()
    }
}

@MainActor
private final class FolderTree: NSViewController, NSOutlineViewDataSource, NSOutlineViewDelegate {
    let outline = NSOutlineView()
    let rows = ["Work", "Work/Drafts", "Work/Notes", "Drafts"].map { NSString(string: $0) }

    override func loadView() {
        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 480, height: 260))
        outline.frame = scroll.bounds
        outline.headerView = nil
        outline.rowHeight = 28
        outline.setAccessibilityLabel("Folders")
        let column = NSTableColumn(identifier: .init("folder"))
        column.width = 420
        outline.addTableColumn(column)
        outline.outlineTableColumn = column
        outline.dataSource = self
        outline.delegate = self
        scroll.documentView = outline
        view = scroll
        outline.reloadData()
        outline.selectRowIndexes([0], byExtendingSelection: false)
    }

    func outlineView(_ outlineView: NSOutlineView, isItemExpandable item: Any) -> Bool {
        item as? NSString === rows[0]
    }

    func outlineView(_ outlineView: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int {
        item == nil || item as? NSString === rows[0] ? 2 : 0
    }

    func outlineView(_ outlineView: NSOutlineView, child index: Int, ofItem item: Any?) -> Any {
        rows[item == nil ? index * 3 : index + 1]
    }

    func outlineView(_ outlineView: NSOutlineView, viewFor column: NSTableColumn?, item: Any) -> NSView? {
        guard let path = item as? NSString else { return nil }
        return NSTextField(labelWithString: path.lastPathComponent)
    }
}
