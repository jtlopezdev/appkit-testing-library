import AppKit
import AppKitTesting
import Testing

@Test(arguments: ArrowKeyFlags.allCases)
@MainActor
func selectingTagsWithTheKeyboard(flags: ArrowKeyFlags) throws {
    let source = TagList()
    let host = try AppKitHost(source)
    defer { host.close() }
    host.arrowKeyFlags = flags
    let table = try host.getByRole(.table, name: "Tags")
    try table.requestFirstResponder()
    #expect(try table.hasFocus())
    try host.pressKey(.downArrow)
    let one = try table.tableSnapshot()
    #expect(one.axSelectedRowIndexes == [1])
    #expect(one.nativeSelectedRowIndexes == [1])
    try host.pressKey(.downArrow, modifiers: .shift)
    let two = try table.tableSnapshot()
    #expect(two.axSelectedRowIndexes == [1, 2])
    #expect(two.nativeSelectedRowIndexes == [1, 2])
    #expect(
        two.visibleRows.filter { two.axSelectedRowIndexes.contains($0.index) }
            .flatMap(\.staticTexts) == ["Review", "Ready"])
    #expect(try host.getByRole(.staticText, identifier: "summary").value == "Review, Ready")
}

@Test @MainActor
func selectingATagByTypingItsPrefix() throws {
    let host = try AppKitHost(TagList())
    defer { host.close() }
    let table = try host.getByRole(.table, name: "Tags")
    try table.requestFirstResponder()
    #expect(try table.hasFocus())
    try host.typeText("rea")
    let result = try table.tableSnapshot()
    #expect(result.axSelectedRowIndexes == [2])
    #expect(result.nativeSelectedRowIndexes == [2])
    #expect(result.visibleRows.first { $0.index == 2 }?.staticTexts == ["Ready"])
    #expect(try host.getByRole(.staticText, identifier: "summary").value == "Ready")
}

@MainActor
private final class TagList: NSViewController, NSTableViewDataSource, NSTableViewDelegate {
    let tags = ["Draft", "Review", "Ready"]
    let table = NSTableView()
    let summary = NSTextField(labelWithString: "")

    override func loadView() {
        let root = NSView(frame: NSRect(x: 0, y: 0, width: 400, height: 240))
        let scroll = NSScrollView(frame: NSRect(x: 20, y: 60, width: 360, height: 160))
        table.frame = scroll.bounds
        table.headerView = nil
        table.setAccessibilityLabel("Tags")
        table.allowsMultipleSelection = true
        table.addTableColumn(NSTableColumn(identifier: .init("tag")))
        table.dataSource = self
        table.delegate = self
        scroll.documentView = table
        root.addSubview(scroll)
        summary.setAccessibilityIdentifier("summary")
        summary.frame = NSRect(x: 20, y: 20, width: 360, height: 24)
        root.addSubview(summary)
        view = root
        table.reloadData()
        table.selectRowIndexes([0], byExtendingSelection: false)
    }

    func numberOfRows(in tableView: NSTableView) -> Int { tags.count }

    func tableView(_ tableView: NSTableView, viewFor column: NSTableColumn?, row: Int) -> NSView? {
        NSTextField(labelWithString: tags[row])
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        summary.stringValue = table.selectedRowIndexes.map { tags[$0] }.joined(separator: ", ")
    }
}
