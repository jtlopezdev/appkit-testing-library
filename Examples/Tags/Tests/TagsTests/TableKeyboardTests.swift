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
    let table = try host.byRole(.table, name: "Tags").exactlyOne()
    try table.requestFirstResponder()
    try checkSelection(in: table, host: host, rows: [0], titles: ["Draft"])
    try host.pressKey(.downArrow)
    try checkSelection(in: table, host: host, rows: [1], titles: ["Review"])
    try host.pressKey(.downArrow, modifiers: .shift)
    try checkSelection(in: table, host: host, rows: [1, 2], titles: ["Review", "Ready"])
}

@Test @MainActor
func selectingATagByTypingItsPrefix() throws {
    let host = try AppKitHost(TagList())
    defer { host.close() }
    let table = try host.byRole(.table, name: "Tags").exactlyOne()
    try table.requestFirstResponder()
    try checkSelection(in: table, host: host, rows: [0], titles: ["Draft"])
    try host.typePrintableASCII("rea")
    try checkSelection(in: table, host: host, rows: [2], titles: ["Ready"])
}

// The next key can hide a stale summary or a mistake in the initial selection.
@MainActor
private func checkSelection(
    in table: Element, host: AppKitHost, rows: [Int], titles: [String],
    sourceLocation: SourceLocation = #_sourceLocation
) throws {
    let snapshot = try table.tableSnapshot()
    let accessible = Array(snapshot.axSelectedRowIndexes)
    let native = Array(snapshot.nativeSelectedRowIndexes)
    #expect(accessible == rows, sourceLocation: sourceLocation)
    #expect(native == rows, sourceLocation: sourceLocation)

    let visible = snapshot.visibleRows.filter { rows.contains($0.index) }
    let indexes = visible.map(\.index)
    let labels = visible.map(\.staticTexts)
    #expect(indexes == rows, sourceLocation: sourceLocation)
    #expect(labels == titles.map { [$0] }, sourceLocation: sourceLocation)
    let summary = try host.byRole(.staticText, identifier: "summary").read().value
    #expect(summary == titles.joined(separator: ", "), sourceLocation: sourceLocation)
    let focused = try table.hasFocusNow()
    try #require(focused == true, sourceLocation: sourceLocation)
    try host.checkIsolation()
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
