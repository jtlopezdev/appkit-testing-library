import AppKit
import AppKitTesting
import Testing

/// Each run starts on a fresh table. Calculate the selected indexes without
/// consulting the control. A different record can have the same visible title.
@MainActor
struct TableSequenceTests {
    @Test func compareTableNavigationWithContiguousRanges() async throws {
        let extended = ProcessInfo.processInfo.environment["APPKIT_TESTING_STRESS"] == "1"
        let seeds: Range<UInt64> = 1000..<(extended ? 1020 : 1001)
        let start = ContinuousClock.now
        var steps = 0
        for includeNumericPad in [true, false] {
            for seed in seeds {
                try await run(seed, includeNumericPad: includeNumericPad, count: 150)
                steps += 150
            }
        }
        #expect(steps == (extended ? 6000 : 300))
        print("MEASURE  \(steps) verified table moves in \(start.duration(to: .now))")
    }

    private func run(_ seed: UInt64, includeNumericPad: Bool, count: Int) async throws {
        let source = Records()
        let host = try AppKitHost(source)
        defer { host.close() }
        host.arrowKeysIncludeNumericPad = includeNumericPad
        let table = try host.byRole(.table, name: "Records").exactlyOne()
        let result = host.byRole(.staticText, identifier: "picked")
        try table.focus()

        func read(_ expected: IndexSet, at index: Int, step: Int) throws {
            let state = try table.tableSnapshot
            let cursor = state.visibleRows.first { $0.index == index }
            let receipt = try result.read().value
            let wanted = expected.map { "R\($0 + 10_000)" }.joined(separator: " ")
            let correct =
                state.axRowCount == 401 && state.nativeRowCount == 401
                && state.axSelectedRowIndexes == expected && state.nativeSelectedRowIndexes == expected
                && receipt == wanted && cursor?.isFullyVisible == true
                && cursor?.staticTexts == [index == 200 ? "Zephyr" : "Record \(index % 17)"]
            try #require(
                correct,
                """
                numericPad=\(includeNumericPad), seed \(seed), step \(step), expected \(wanted) at \(index), got \(receipt ?? "nil").
                AX \(Array(state.axSelectedRowIndexes)), native \(Array(state.nativeSelectedRowIndexes)),
                viewport \(state.visibleRows.map(\.index)), row \(String(describing: cursor?.staticTexts)).
                """)
            try #require(try table.isFocused)
        }

        // Home and End scroll independently of selection. Native type-select
        // then chooses a record that was outside both sampled viewports.
        try read([0], at: 0, step: -3)
        try host.pressKey(.end)
        try read([0], at: 400, step: -2)
        try host.pressKey(.home)
        try read([0], at: 0, step: -1)
        try host.typePrintableASCII("z")
        try read([200], at: 200, step: 0)

        var random = seed
        var anchor = 200
        var cursor = anchor
        for step in 1...count {
            random = random &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            let direction = random >> 63 == 0 ? -1 : 1
            let extend = (random >> 32) % 4 != 0
            // An unmodified arrow moves one row from the moving end of
            // the selection, even when it points back toward the anchor.
            cursor += direction
            if !extend { anchor = cursor }
            let expected = IndexSet(integersIn: min(anchor, cursor)...max(anchor, cursor))
            try host.pressKey(direction == 1 ? .downArrow : .upArrow, modifiers: extend ? .shift : [])
            try read(expected, at: cursor, step: step)
            if step.isMultiple(of: 25) { await Task.yield() }
        }
        try host.checkIsolation()
    }
}

@MainActor
private final class Records: NSViewController, NSTableViewDataSource, NSTableViewDelegate {
    private let records = (10_000...10_400).map { "R\($0)" }
    private let table = NSTableView()
    private let picked = NSTextField(labelWithString: "")

    override func loadView() {
        view = NSView(frame: NSRect(x: 0, y: 0, width: 640, height: 480))
        let scroll = NSScrollView(frame: NSRect(x: 12, y: 60, width: 450, height: 155))
        table.frame = scroll.bounds
        table.headerView = nil
        table.rowHeight = 26
        table.setAccessibilityLabel("Records")
        let column = NSTableColumn(identifier: .init("title"))
        column.width = 380
        table.addTableColumn(column)
        table.allowsMultipleSelection = true
        table.delegate = self
        table.dataSource = self
        scroll.documentView = table
        view.addSubview(scroll)
        picked.frame = NSRect(x: 12, y: 20, width: 590, height: 24)
        picked.setAccessibilityIdentifier("picked")
        view.addSubview(picked)
        table.reloadData()
        table.selectRowIndexes([0], byExtendingSelection: false)
    }

    func numberOfRows(in tableView: NSTableView) -> Int { records.count }

    private func title(_ row: Int) -> String {
        row == 200 ? "Zephyr" : "Record \(row % 17)"
    }

    func tableView(_ tableView: NSTableView, typeSelectStringFor column: NSTableColumn?, row: Int) -> String?
    {
        title(row)
    }

    func tableView(_ tableView: NSTableView, viewFor column: NSTableColumn?, row: Int) -> NSView? {
        let id = NSUserInterfaceItemIdentifier("record")
        let cell =
            tableView.makeView(withIdentifier: id, owner: nil) as? NSTextField
            ?? NSTextField(labelWithString: "")
        cell.identifier = id
        cell.stringValue = title(row)
        return cell
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        picked.stringValue = table.selectedRowIndexes.map { records[$0] }.joined(separator: " ")
    }
}
