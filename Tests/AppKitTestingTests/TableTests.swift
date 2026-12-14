import AppKit
import AppKitTesting
import Testing

@MainActor
struct TableTests {
    @Test func readsSelectionAndMountedContentWithoutMaterializingOtherRows() throws {
        let list = ListFixture()
        let host = try AppKitHost(list)
        defer { host.close() }
        list.table.selectRowIndexes([1, 2], byExtendingSelection: false)
        // A flipped clip view can transiently display the last rows while mounting.
        let prior = list.producedRows
        #expect(list.table.rowView(atRow: 999, makeIfNecessary: false) == nil)
        let search = try host.getByRole(.textField, name: "Filter", subrole: .searchField)
        #expect(search.isEditable == true)
        let table = try host.getByRole(.table, name: "People")
        let state = try table.tableSnapshot()
        #expect(state.rowCount == 1000)
        #expect(state.nativeRowCount == 1000)
        #expect(state.selectedRows == [1, 2])
        #expect(state.nativeSelectedRows == state.selectedRows)
        #expect(state.visibleRows.first?.staticTexts == ["Person 0"])
        #expect(state.visibleRows.first?.isFullyVisible == true)
        #expect(state.visibleRows.count < 20)
        #expect(list.producedRows == prior)
        #expect(list.table.rowView(atRow: 999, makeIfNecessary: false) == nil)
        expectFailure(.unsupported) { _ = try host.queryByRole(.row) }
        expectFailure(.unsupported) { _ = try host.getByRole(.staticText, within: table) }
        expectFailure(.unsupported) { _ = try search.tableSnapshot() }
        expectFailure(.unsupported) { try host.requireCompleteTree() }
    }

    @Test func scrollAndReloadYieldFreshRowsAndPreserveOlderObservations() throws {
        let list = ListFixture()
        let host = try AppKitHost(list)
        defer { host.close() }
        list.table.headerView = nil
        let table = try host.getByRole(.table)
        let old = try table.tableSnapshot()
        list.table.scrollRowToVisible(999)
        let latest = try table.tableSnapshot()
        #expect(latest.visibleRows.last?.staticTexts == ["Person 999"])
        #expect(old.visibleRows.first?.index == 0)
        list.count = 0
        list.table.reloadData()
        let empty = try table.tableSnapshot()
        #expect(empty.rowCount == 0)
        #expect(empty.visibleRows.isEmpty)
        #expect(empty.selectedRows.isEmpty)
        #expect(latest.rowCount == 1000)
    }

    @Test func anUnavailableSelectionMustNotFallBackToNativeState() throws {
        let list = ListFixture()
        let host = try AppKitHost(list)
        defer { host.close() }
        list.table.selectRowIndexes([0], byExtendingSelection: false)
        let table = try host.getByRole(.table)
        list.table.refuseSelection = true
        expectFailure(.unsupported) { _ = try table.tableSnapshot() }
        #expect(list.table.selectedRow == 0)
    }

    @Test func aNativeAndAccessibilityMismatchRemainsObservable() throws {
        let list = ListFixture()
        let host = try AppKitHost(list)
        defer { host.close() }
        list.table.selectRowIndexes([2], byExtendingSelection: false)
        list.table.maskSelection = true
        let state = try host.getByRole(.table).tableSnapshot()
        #expect(state.selectedRows.isEmpty)
        #expect(state.nativeSelectedRows == [2])
    }
}

private final class ResultsTable: NSTableView {
    var refuseSelection = false
    var maskSelection = false
    override func isAccessibilitySelectorAllowed(_ selector: Selector) -> Bool {
        if selector == #selector(NSAccessibilityProtocol.accessibilitySelectedRows), refuseSelection {
            return false
        }
        return super.isAccessibilitySelectorAllowed(selector)
    }

    override func accessibilitySelectedRows() -> [any NSAccessibilityRow]? {
        maskSelection ? [] : super.accessibilitySelectedRows()
    }
}

@MainActor
private final class ListFixture: NSViewController, NSTableViewDataSource, NSTableViewDelegate {
    let table = ResultsTable()
    var count = 1000
    var producedRows: [Int] = []

    override func loadView() {
        view = NSView(frame: NSRect(x: 0, y: 0, width: 500, height: 300))
        let search = NSSearchField(frame: NSRect(x: 16, y: 232, width: 360, height: 24))
        search.setAccessibilityLabel("Filter")
        view.addSubview(search)
        let scroll = NSScrollView(frame: NSRect(x: 16, y: 16, width: 370, height: 166))
        scroll.hasVerticalScroller = true
        table.frame = scroll.bounds
        let column = NSTableColumn(identifier: .init("person"))
        column.width = 340
        table.addTableColumn(column)
        table.setAccessibilityLabel("People")
        table.rowHeight = 28
        table.allowsMultipleSelection = true
        table.dataSource = self
        table.delegate = self
        scroll.documentView = table
        view.addSubview(scroll)
        table.reloadData()
    }

    func numberOfRows(in tableView: NSTableView) -> Int { count }
    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        producedRows.append(row)
        return NSTextField(labelWithString: "Person \(row)")
    }
}
