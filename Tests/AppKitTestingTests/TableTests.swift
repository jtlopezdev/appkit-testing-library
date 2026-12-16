import AppKit
import AppKitTesting
import Testing

@MainActor
struct TableTests {
    @Test func aMountedCellMayUseACaptionAcrossTheSameContentView() throws {
        let list = ListFixture()
        list.count = 2
        let host = try AppKitHost(list)
        defer { host.close() }
        let caption = NSTextField(labelWithString: "Assigned contact")
        list.view.addSubview(caption)
        let people = try host.byRole(.table, name: "People").exactlyOne()
        try #require(try people.tableSnapshot().visibleRows.first?.staticTexts == ["Person 0"])
        let label = try #require(list.table.view(atColumn: 0, row: 0, makeIfNecessary: false) as? NSTextField)
        label.setAccessibilityTitleUIElement(caption)
        let named = try people.tableSnapshot()
        #expect(named.visibleRows.flatMap(\.staticTexts) == ["Assigned contact", "Person 1"])
        caption.removeFromSuperview()
        let detached = try people.tableSnapshot()
        #expect(detached.visibleRows.flatMap(\.staticTexts) == ["Person 0", "Person 1"])
        try host.checkIsolation()
    }

    @Test func readsSelectionAndMountedContentWithoutMaterializingOtherRows() throws {
        let list = ListFixture()
        let host = try AppKitHost(list)
        defer { host.close() }
        list.table.selectRowIndexes([1, 2], byExtendingSelection: false)
        // A flipped clip view can transiently display the last rows while mounting.
        let prior = list.producedRows
        #expect(list.table.rowView(atRow: 999, makeIfNecessary: false) == nil)
        let search = try host.byRole(.textField, name: "Filter", subrole: .searchField).exactlyOne()
        #expect(search.atLookup.isEditable == true)
        let table = try host.byRole(.table, name: "People").exactlyOne()
        let state = try table.tableSnapshot()
        #expect(state.axRowCount == 1000)
        #expect(state.nativeRowCount == 1000)
        #expect(state.axSelectedRowIndexes == [1, 2])
        #expect(state.nativeSelectedRowIndexes == state.axSelectedRowIndexes)
        #expect(state.visibleRows.first?.staticTexts == ["Person 0"])
        #expect(state.visibleRows.first?.isFullyVisible == true)
        #expect(state.visibleRows.count < 20)
        #expect(list.producedRows == prior)
        #expect(list.table.rowView(atRow: 999, makeIfNecessary: false) == nil)
        expectFailure(.unsupported) { _ = try host.byRole(.row).atMostOne() }
        expectFailure(.unsupported) { _ = try host.byRole(.staticText, within: table).exactlyOne() }
        expectFailure(.unsupported) { _ = try search.tableSnapshot() }
        expectFailure(.unsupported) { try host.requireCompleteTree() }
    }

    @Test func aSpaceReservingScrollerLeavesTheFirstRowFullyVisible() throws {
        let list = ListFixture()
        list.scrollerStyle = .legacy
        let host = try AppKitHost(list)
        defer { host.close() }
        let table = try host.byRole(.table, name: "People").exactlyOne()
        let state = try table.tableSnapshot()
        let scroll = try #require(list.table.enclosingScrollView)
        try #require(scroll.contentSize.width < scroll.bounds.width)
        let row = list.table.rect(ofRow: 0)
        let viewport = list.table.visibleRect
        #expect(viewport.contains(row))
        #expect(state.visibleRows.first?.isFullyVisible == true)

        // A row may fit vertically while part of its content is clipped horizontally.
        let column = try #require(list.table.tableColumns.first)
        column.width = scroll.bounds.width * 2
        let clipped = try table.tableSnapshot()
        let wideRow = list.table.rect(ofRow: 0)
        let clip = list.table.visibleRect
        try #require(wideRow.minY >= clip.minY && wideRow.maxY <= clip.maxY)
        try #require(wideRow.width > clip.width)
        #expect(clipped.visibleRows.first?.isFullyVisible == false)
        #expect(state.visibleRows.first?.isFullyVisible == true)
        try host.checkIsolation()
    }

    @Test func reloadWithNoViewportSizeChangeReflectsTheVisibleCells() throws {
        let list = ListFixture()
        list.count = 4
        let host = try AppKitHost(list)
        defer { host.close() }
        let table = try host.byRole(.table).exactlyOne()
        #expect(try table.tableSnapshot().visibleRows.count == 4)
        list.count = 0
        list.table.reloadData()
        #expect(try table.tableSnapshot().visibleRows.isEmpty)
        list.count = 3
        list.table.reloadData()
        list.table.selectRowIndexes([0], byExtendingSelection: false)
        let state = try table.tableSnapshot()
        #expect(state.visibleRows.map(\.index) == [0, 1, 2])
    }

    @Test func scrollAndReloadYieldFreshRowsAndPreserveOlderObservations() throws {
        let list = ListFixture()
        let host = try AppKitHost(list)
        defer { host.close() }
        list.table.headerView = nil
        let table = try host.byRole(.table).exactlyOne()
        let old = try table.tableSnapshot()
        list.table.scrollRowToVisible(999)
        let latest = try table.tableSnapshot()
        #expect(latest.visibleRows.last?.staticTexts == ["Person 999"])
        #expect(old.visibleRows.first?.index == 0)
        list.count = 0
        list.table.reloadData()
        let empty = try table.tableSnapshot()
        #expect(empty.axRowCount == 0)
        #expect(empty.visibleRows.isEmpty)
        #expect(empty.axSelectedRowIndexes.isEmpty)
        #expect(latest.axRowCount == 1000)
        list.count = 4
        list.table.reloadData()
        let restored = try table.tableSnapshot()
        #expect(restored.visibleRows.map(\.index) == [0, 1, 2, 3])
        #expect(restored.visibleRows.first?.staticTexts == ["Person 0"])
    }

    @Test func opaqueRowsCannotProveAbsenceAndAScopedSiblingStillCan() async throws {
        let list = ListFixture()
        let host = try AppKitHost(list)
        defer { host.close() }
        let absent = host.byRole(.staticText, name: "Person 0")
        expectFailure(.unsupported) { _ = try absent.atMostOne() }
        expectFailure(.unsupported) { _ = try absent.all() }
        do {
            _ = try await absent.waitForCount(0, timeout: .zero)
            Issue.record("An uninspectable row passed as absent.")
        } catch let error as AppKitTestError {
            #expect(error.reason == .unsupported)
        }
        let group = NSView()
        group.setAccessibilityElement(true)
        group.setAccessibilityRole(.group)
        group.setAccessibilityLabel("Buttons")
        list.view.addSubview(group)
        let scope = try host.byRole(.group, name: "Buttons").exactlyOne()
        #expect(try host.byRole(.staticText, within: scope).atMostOne() == nil)
        Task { @MainActor in group.addSubview(NSTextField(labelWithString: "Ready")) }
        let ready = try await host.byRole(.staticText, name: "Ready").wait()
        #expect(ready.atLookup.name == "Ready")
    }

    @Test func waitingForATableCanStartBeforeItIsAttached() async throws {
        let root = NSView()
        let host = try AppKitHost(root)
        defer { host.close() }
        let people = host.byRole(.table, name: "People")
        let failure = await #expect(throws: AppKitTestError.self) {
            _ = try await people.waitForTable(timeout: .zero) { _ in
                Issue.record("No table is mounted yet.")
                return true
            }
        }
        #expect(failure?.reason == .timedOut)
        #expect(failure?.description.contains("last observed absent") == true)
        let list = ListFixture()
        list.count = 2
        let attachment = Task { @MainActor in root.addSubview(list.view) }
        defer { attachment.cancel() }
        let state = try await people.waitForTable { $0.axRowCount == 2 }
        await attachment.value
        #expect(state.nativeRowCount == 2)
        #expect(state.visibleRows.first?.staticTexts == ["Person 0"])
    }

    @Test func tableWaitReturnsTheSatisfyingObservationAndReportsBothSelections() async throws {
        let list = ListFixture()
        let host = try AppKitHost(list)
        defer { host.close() }
        let results = host.byRole(.table, name: "People")
        Task { @MainActor in list.table.selectRowIndexes([1], byExtendingSelection: false) }
        let chosen = try await results.waitForTable { $0.axSelectedRowIndexes == [1] }
        list.table.maskSelection = true
        #expect(chosen.axSelectedRowIndexes == [1])
        #expect(chosen.nativeSelectedRowIndexes == [1])
        do {
            _ = try await results.waitForTable(timeout: .zero) { $0.axSelectedRowIndexes == [1] }
            Issue.record("The hidden selection passed as selected")
        } catch let error as AppKitTestError {
            #expect(error.reason == .timedOut)
            #expect(error.description.contains("AX 1000 rows, selected []"))
            #expect(error.description.contains("native 1000 rows, selected [1]"))
        }
    }

    @Test(arguments: [false, true])
    func equalSizedResultsAndLateDeliveryNeedContentAssertions(acceptsStale: Bool) async throws {
        let list = ListFixture()
        list.count = 2
        let host = try AppKitHost(list)
        defer { host.close() }
        let rows = host.byRole(.table, name: "People")
        let first = try await rows.waitForTable(timeout: .zero) { $0.axRowCount == 2 }
        #expect(first.visibleRows.first?.staticTexts == ["Person 0"])

        let response = Task { @MainActor in list.replaceNames(with: "Updated") }
        let fresh = try await rows.waitForTable { state in
            state.axRowCount == 2 && state.visibleRows.first?.staticTexts == ["Updated 0"]
        }
        await response.value
        #expect(fresh.visibleRows.last?.staticTexts == ["Updated 1"])

        // A satisfied wait cannot guarantee the UI will stay correct. Deliver
        // the older response last and observe the state after its handler ends.
        let late = Task { @MainActor in
            if acceptsStale { list.replaceNames(with: "Stale") }
        }
        await late.value
        let final = try rows.exactlyOne().tableSnapshot()
        #expect(final.axRowCount == first.axRowCount)
        #expect(final.visibleRows.first?.staticTexts == (acceptsStale ? ["Stale 0"] : ["Updated 0"]))
        #expect((fresh == final) == !acceptsStale)
    }

    @Test func invalidRowsAndRepeatedSelectionAreRejected() throws {
        let list = ListFixture()
        let host = try AppKitHost(list)
        defer { host.close() }
        let table = try host.byRole(.table).exactlyOne()
        let row = RowProxy()
        list.table.exposedRows = [row, row]
        list.table.exposedSelection = [row]
        expectFailure(.rejected) { _ = try table.tableSnapshot() }
        list.table.exposedRows = [row]
        list.table.exposedSelection = [row, row]
        expectFailure(.rejected) { _ = try table.tableSnapshot() }
        list.table.exposedSelection = [RowProxy()]
        expectFailure(.rejected) { _ = try table.tableSnapshot() }
    }

    @Test func anUnavailableSelectionMustNotFallBackToNativeState() throws {
        let list = ListFixture()
        let host = try AppKitHost(list)
        defer { host.close() }
        list.table.selectRowIndexes([0], byExtendingSelection: false)
        let table = try host.byRole(.table).exactlyOne()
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
        let state = try host.byRole(.table).exactlyOne().tableSnapshot()
        #expect(state.axSelectedRowIndexes.isEmpty)
        #expect(state.nativeSelectedRowIndexes == [2])
    }
}

private final class RowProxy: NSAccessibilityElement, NSAccessibilityRow {
    override func accessibilityIdentifier() -> String { "row" }
    override func accessibilityIndex() -> Int { 0 }
}

private final class ResultsTable: NSTableView {
    var exposedRows: [any NSAccessibilityRow]?
    var exposedSelection: [any NSAccessibilityRow]?
    var refuseSelection = false
    var maskSelection = false
    var hideDuringSelection = false
    var invalidLookups: [Int] = []
    var beforeLookup: (() -> Void)?
    var overrideRange: NSRange?

    override func rows(in rect: NSRect) -> NSRange {
        overrideRange ?? super.rows(in: rect)
    }

    override func rowView(atRow row: Int, makeIfNecessary: Bool) -> NSTableRowView? {
        let update = beforeLookup
        beforeLookup = nil
        update?()
        // Contain a regression in the test process. Native out-of-bounds
        // access raises an Objective-C exception that Swift cannot catch.
        guard row >= 0, row < numberOfRows else {
            invalidLookups.append(row)
            return nil
        }
        return super.rowView(atRow: row, makeIfNecessary: makeIfNecessary)
    }
    override func isAccessibilitySelectorAllowed(_ selector: Selector) -> Bool {
        if selector == #selector(NSAccessibilityProtocol.accessibilitySelectedRows), refuseSelection {
            return false
        }
        return super.isAccessibilitySelectorAllowed(selector)
    }

    override func accessibilityRows() -> [any NSAccessibilityRow]? {
        if let exposedRows { return exposedRows }
        return super.accessibilityRows()
    }

    override func accessibilitySelectedRows() -> [any NSAccessibilityRow]? {
        if hideDuringSelection {
            hideDuringSelection = false
            isHidden = true
        }
        if let exposedSelection { return exposedSelection }
        return maskSelection ? [] : super.accessibilitySelectedRows()
    }
}

private final class ChangingRowLabel: NSTextField {
    var beforeLabel: (() -> Void)?

    override func isAccessibilitySelectorAllowed(_ selector: Selector) -> Bool {
        if selector == #selector(NSAccessibilityProtocol.accessibilityLabel), let change = beforeLabel {
            beforeLabel = nil
            change()
        }
        return super.isAccessibilitySelectorAllowed(selector)
    }
}

@MainActor
private final class ListFixture: NSViewController, NSTableViewDataSource, NSTableViewDelegate {
    let table = ResultsTable()
    var scrollerStyle: NSScroller.Style?
    var count = 1000
    private var prefix = "Person"

    func replaceNames(with value: String) {
        prefix = value
        table.reloadData()
    }
    var producedRows: [Int] = []
    var observedRow: Int?
    weak var observedLabel: ChangingRowLabel?

    override func loadView() {
        view = NSView(frame: NSRect(x: 0, y: 0, width: 500, height: 300))
        let search = NSSearchField(frame: NSRect(x: 16, y: 232, width: 360, height: 24))
        search.setAccessibilityLabel("Filter")
        view.addSubview(search)
        let scroll = NSScrollView(frame: NSRect(x: 16, y: 16, width: 370, height: 166))
        if let scrollerStyle { scroll.scrollerStyle = scrollerStyle }
        scroll.hasVerticalScroller = true
        // Leave room for both a legacy vertical scroller and AppKit's row insets.
        table.frame = NSRect(origin: .zero, size: scroll.contentSize)
        table.autoresizingMask = [.width]
        let column = NSTableColumn(identifier: .init("person"))
        column.width = 300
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
        if row == observedRow {
            let label = ChangingRowLabel(labelWithString: "\(prefix) \(row)")
            observedLabel = label
            return label
        }
        return NSTextField(labelWithString: "\(prefix) \(row)")
    }
}

extension TableTests {
    @Test func aShrinkingTableCannotRequestRowsThatNoLongerExist() throws {
        let list = ListFixture()
        list.count = 20
        list.observedRow = 0
        let host = try AppKitHost(list)
        defer { host.close() }
        let table = try host.byRole(.table).exactlyOne()
        let before = try table.tableSnapshot()
        try #require(before.visibleRows.count > 3)
        let label = try #require(list.observedLabel)
        label.beforeLabel = {
            list.count = 3
            list.replaceNames(with: "New")
        }
        expectFailure(.stale) { _ = try table.tableSnapshot() }
        #expect(list.table.numberOfRows == 3)
        #expect(list.table.invalidLookups.isEmpty)
        let fresh = try table.tableSnapshot()
        #expect(fresh.visibleRows.flatMap(\.staticTexts) == ["New 0", "New 1", "New 2"])
        #expect(before.visibleRows.first?.staticTexts == ["Person 0"])
        try host.checkIsolation()
    }

    @Test func aCompletedReloadCanClampTheScrollPositionBeforeReadingRows() throws {
        let list = ListFixture()
        let host = try AppKitHost(list)
        defer { host.close() }
        list.table.headerView = nil
        let table = try host.byRole(.table).exactlyOne()
        list.table.scrollRowToVisible(999)
        try #require(try table.tableSnapshot().visibleRows.last?.index == 999)
        list.count = 4
        list.replaceNames(with: "New")
        let current = try table.tableSnapshot()
        #expect(current.axRowCount == 4)
        #expect(current.nativeRowCount == 4)
        #expect(current.visibleRows.flatMap(\.staticTexts) == ["New 0", "New 1", "New 2", "New 3"])
        #expect(list.table.invalidLookups.isEmpty)
        try host.checkIsolation()
    }

    @Test func cellReadsCannotCombineSelectionScrollingOrContentFromTwoStates() throws {
        for change in ["selection", "scroll", "reload"] {
            let list = ListFixture()
            list.count = 20
            list.observedRow = 0
            let host = try AppKitHost(list)
            defer { host.close() }
            let table = try host.byRole(.table).exactlyOne()
            let initial = try table.tableSnapshot()
            try #require(initial.visibleRows.first?.index == 0)
            let label = try #require(list.observedLabel)
            label.beforeLabel = {
                switch change {
                case "selection": list.table.selectRowIndexes([1], byExtendingSelection: false)
                case "scroll": list.table.scrollRowToVisible(19)
                default: list.replaceNames(with: "New")
                }
            }
            expectFailure(.stale) { _ = try table.tableSnapshot() }
            let fresh = try table.tableSnapshot()
            switch change {
            case "selection":
                #expect(fresh.nativeSelectedRowIndexes == [1])
                #expect(fresh.axSelectedRowIndexes == [1])
            case "scroll": #expect(fresh.visibleRows.last?.index == 19)
            default: #expect(fresh.visibleRows.first?.staticTexts == ["New 0"])
            }
            #expect(list.table.invalidLookups.isEmpty)
            try host.checkIsolation()
        }
    }

    @Test func anInvalidVisibleRangeCannotReachRowLookup() throws {
        let list = ListFixture()
        let host = try AppKitHost(list)
        defer { host.close() }
        let table = try host.byRole(.table).exactlyOne()
        _ = try table.tableSnapshot()
        list.table.overrideRange = NSRange(location: list.count, length: 1)
        defer { list.table.overrideRange = nil }
        expectFailure(.rejected) { _ = try table.tableSnapshot() }
        #expect(list.table.invalidLookups.isEmpty)
        try host.checkIsolation()
    }

    @Test func nativeKeyboardNavigationExtendsAndShrinksASelectionWhileScrolling() throws {
        let list = ListFixture()
        let host = try AppKitHost(list)
        defer { host.close() }
        list.table.headerView = nil
        list.table.selectRowIndexes([0], byExtendingSelection: false)
        let table = try host.byRole(.table, name: "People").exactlyOne()
        let initial = try table.tableSnapshot()
        #expect(!initial.visibleRows.contains { $0.index == 10 })
        try table.requestFirstResponder()
        #expect(try table.hasFocusNow())
        #expect(list.table.window?.firstResponder === list.table)
        func verify(_ indexes: IndexSet) throws {
            let current = try table.tableSnapshot()
            #expect(current.axSelectedRowIndexes == indexes)
            #expect(current.nativeSelectedRowIndexes == indexes)
            #expect(try table.hasFocusNow())
            for index in indexes {
                let row = try #require(current.visibleRows.first { $0.index == index })
                #expect(row.staticTexts == ["Person \(index)"])
                #expect(row.isFullyVisible)
            }
        }
        try verify([0])
        for row in 1...8 {
            try host.pressKey(.downArrow)
            try verify(IndexSet(integer: row))
        }
        try host.pressKey(.downArrow, modifiers: .shift)
        try verify([8, 9])
        try host.pressKey(.downArrow, modifiers: .shift)
        try verify([8, 9, 10])
        try host.pressKey(.upArrow, modifiers: .shift)
        try verify([8, 9])
        #expect(initial.axSelectedRowIndexes == [0])
        #expect(!list.producedRows.contains(500))
        try host.checkIsolation()
    }

    @Test func aDisabledOrDetachedTableCannotTakeFocusFromAnEditor() throws {
        let list = ListFixture()
        let host = try AppKitHost(list)
        defer { host.close() }
        let filter = try host.byRole(.textField, name: "Filter").exactlyOne()
        let table = try host.byRole(.table).exactlyOne()
        try filter.focusForEditing()
        try host.typePrintableASCII("test")
        list.table.isEnabled = false
        expectFailure(.disabled) { try table.requestFirstResponder() }
        #expect(try filter.hasFocusNow())
        list.table.isEnabled = true
        list.table.isHidden = true
        expectFailure(.stale) { try table.requestFirstResponder() }
        #expect(try filter.hasFocusNow())
        #expect(try host.byRole(.textField, name: "Filter").read().value == "test")
        try host.checkIsolation()
    }

    @Test func aSelectionGetterCannotHideTheTableAndReturnAUsableSnapshot() throws {
        let list = ListFixture()
        let host = try AppKitHost(list)
        defer { host.close() }
        let table = try host.byRole(.table).exactlyOne()
        list.table.hideDuringSelection = true
        expectFailure(.stale) { _ = try table.tableSnapshot() }
        #expect(list.table.isHidden)
        try host.checkIsolation()
    }
}

extension TableTests {
    /// Report costs without asserting a timing budget on a shared builder.
    /// Full AX row enumeration must not mount an offscreen cell.
    @Test func measureSnapshotsAcrossTableSizes() async throws {
        for size in [100, 1000, 10_000] {
            let list = ListFixture()
            list.count = size
            let host = try AppKitHost(list)
            defer { host.close() }
            list.table.headerView = nil
            list.table.selectRowIndexes([0], byExtendingSelection: false)
            let table = try host.byRole(.table).exactlyOne()
            let initial = try table.tableSnapshot()
            let prior = list.producedRows
            let origin = list.table.visibleRect.origin
            var times: [Duration] = []
            for _ in 0..<21 {
                let start = ContinuousClock.now
                let current = try table.tableSnapshot()
                times.append(start.duration(to: .now))
                try #require(current.axRowCount == size && current.nativeRowCount == size)
                try #require(current.axSelectedRowIndexes == [0] && current.nativeSelectedRowIndexes == [0])
                try #require(current.visibleRows == initial.visibleRows)
                try #require(current.visibleRows.first?.staticTexts == ["Person 0"])
                try #require(list.table.rowView(atRow: size - 1, makeIfNecessary: false) == nil)
                try #require(list.table.visibleRect.origin == origin)
                try #require(list.producedRows == prior)
                await Task.yield()
            }
            times.sort()
            func milliseconds(_ value: Duration) -> String {
                let components = value.components
                let ms = Double(components.seconds) * 1000 + Double(components.attoseconds) / 1e15
                return String(format: "%.3f", ms)
            }
            print(
                "MEASURE  \(size) rows, 21 warm snapshots, median \(milliseconds(times[10])) ms, p95 \(milliseconds(times[19])) ms"
            )
            try host.checkIsolation()
        }
    }
}

extension TableTests {
    @Test func aLaterCellCannotReturnACombinationOfOldAndNewRecords() throws {
        let list = ListFixture()
        list.count = 4
        list.observedRow = 2
        let host = try AppKitHost(list)
        defer { host.close() }
        let people = try host.byRole(.table, name: "People").exactlyOne()
        list.table.selectRowIndexes([0], byExtendingSelection: false)
        let before = try people.tableSnapshot()
        let labels = try (0..<4).map { index in
            try #require(list.table.view(atColumn: 0, row: index, makeIfNecessary: false) as? NSTextField)
        }
        let hook = try #require(list.observedLabel)
        // A synchronous refresh updates mounted views in place. Count, native
        // indexes, row view identity and the viewport are all unchanged.
        hook.beforeLabel = {
            for (index, label) in labels.enumerated() {
                label.stringValue = "Updated \(index)"
            }
        }
        expectFailure(.stale) { _ = try people.tableSnapshot() }
        let after = try people.tableSnapshot()
        #expect(before.visibleRows.flatMap(\.staticTexts) == (0..<4).map { "Person \($0)" })
        #expect(after.visibleRows.flatMap(\.staticTexts) == (0..<4).map { "Updated \($0)" })
        #expect(after.nativeSelectedRowIndexes == [0])
        #expect(after.axSelectedRowIndexes == [0])
        #expect(list.table.invalidLookups.isEmpty)
        try host.checkIsolation()
    }

    @Test func selectionExposedByAccessibilityCannotChangeBetweenRowReads() throws {
        let list = ListFixture()
        list.count = 4
        list.observedRow = 2
        let host = try AppKitHost(list)
        defer { host.close() }
        let people = try host.byRole(.table, name: "People").exactlyOne()
        list.table.selectRowIndexes([0], byExtendingSelection: false)
        let before = try people.tableSnapshot()
        let hook = try #require(list.observedLabel)
        hook.beforeLabel = { list.table.maskSelection = true }
        expectFailure(.stale) { _ = try people.tableSnapshot() }
        let after = try people.tableSnapshot()
        #expect(before.axSelectedRowIndexes == [0])
        #expect(after.axSelectedRowIndexes.isEmpty)
        #expect(after.nativeSelectedRowIndexes == [0])
        #expect(list.table.invalidLookups.isEmpty)
        try host.checkIsolation()
    }

    @Test func aChangingAXRowListIsDifferentFromAStableCountDisagreement() throws {
        let list = ListFixture()
        list.count = 4
        list.observedRow = 2
        let host = try AppKitHost(list)
        defer { host.close() }
        let people = try host.byRole(.table, name: "People").exactlyOne()
        let before = try people.tableSnapshot()
        let hook = try #require(list.observedLabel)
        hook.beforeLabel = { list.table.exposedRows = [RowProxy()] }
        expectFailure(.stale) { _ = try people.tableSnapshot() }
        let after = try people.tableSnapshot()
        #expect(before.axRowCount == 4)
        #expect(after.axRowCount == 1)
        #expect(after.nativeRowCount == 4)
        #expect(list.table.invalidLookups.isEmpty)
        try host.checkIsolation()
    }
}

extension TableTests {
    @Test func anOffscreenAppendDuringTheReadCannotLeaveAStaleRowCount() throws {
        let list = ListFixture()
        list.count = 100
        list.observedRow = 0
        let host = try AppKitHost(list)
        defer { host.close() }
        list.table.selectRowIndexes([1], byExtendingSelection: false)
        let people = try host.byRole(.table, name: "People").exactlyOne()
        let prior = try people.tableSnapshot()
        let viewport = list.table.visibleRect
        let label = try #require(list.observedLabel)
        label.beforeLabel = {
            list.count += 1
            list.table.noteNumberOfRowsChanged()
        }
        expectFailure(.stale) { _ = try people.tableSnapshot() }
        #expect(list.table.visibleRect == viewport)
        #expect(list.table.selectedRowIndexes == [1])
        let fresh = try people.tableSnapshot()
        #expect(prior.nativeRowCount == 100 && prior.axRowCount == 100)
        #expect(fresh.nativeRowCount == 101 && fresh.axRowCount == 101)
        #expect(fresh.axSelectedRowIndexes == [1] && fresh.nativeSelectedRowIndexes == [1])
        #expect(fresh.visibleRows == prior.visibleRows)
        #expect(!list.producedRows.contains(100))
        #expect(list.table.invalidLookups.isEmpty)
        try host.checkIsolation()
    }

    @Test func anEmptyViewportAndAnEmptyResultSetGiveDifferentCounts() throws {
        let list = ListFixture()
        list.count = 12
        let host = try AppKitHost(list)
        defer { host.close() }
        list.table.selectRowIndexes([8], byExtendingSelection: false)
        let people = try host.byRole(.table, name: "People").exactlyOne()
        let prior = try people.tableSnapshot()
        try #require(!prior.visibleRows.isEmpty)
        let scroll = try #require(list.table.enclosingScrollView)
        let original = scroll.frame.origin
        list.view.clipsToBounds = true
        scroll.setFrameOrigin(NSPoint(x: list.view.bounds.maxX + 30, y: original.y))
        let clipped = try people.tableSnapshot()
        #expect(list.table.visibleRect.isEmpty)
        #expect(clipped.visibleRows.isEmpty)
        #expect(clipped.axRowCount == 12 && clipped.nativeRowCount == 12)
        #expect(clipped.axSelectedRowIndexes == [8] && clipped.nativeSelectedRowIndexes == [8])
        // Also cover a table that uses the NSNotFound empty-range sentinel.
        list.table.overrideRange = NSRange(location: NSNotFound, length: 0)
        #expect(try people.tableSnapshot() == clipped)
        list.table.overrideRange = nil
        scroll.setFrameOrigin(original)
        #expect(try people.tableSnapshot().visibleRows == prior.visibleRows)
        list.count = 0
        list.table.reloadData()
        let empty = try people.tableSnapshot()
        #expect(empty.visibleRows.isEmpty)
        #expect(empty.axRowCount == 0 && empty.nativeRowCount == 0)
        #expect(empty.axSelectedRowIndexes.isEmpty && empty.nativeSelectedRowIndexes.isEmpty)
        #expect(list.table.invalidLookups.isEmpty)
        try host.checkIsolation()
    }

    @Test func reloadingOnTheSecondRowLookupInvalidatesTheOldView() throws {
        let list = ListFixture()
        list.count = 12
        list.observedRow = 0
        let host = try AppKitHost(list)
        defer { host.close() }
        let table = try host.byRole(.table, name: "People").exactlyOne()
        let before = try table.tableSnapshot()
        let label = try #require(list.observedLabel)
        label.beforeLabel = { [weak list] in
            list?.table.beforeLookup = { list?.replaceNames(with: "Reloaded") }
        }
        expectFailure(.stale) { _ = try table.tableSnapshot() }
        let fresh = try table.tableSnapshot()
        #expect(before.visibleRows.first?.staticTexts == ["Person 0"])
        #expect(fresh.visibleRows.first?.staticTexts == ["Reloaded 0"])
        #expect(before.nativeRowCount == fresh.nativeRowCount)
        #expect(list.table.invalidLookups.isEmpty)
        try host.checkIsolation()
    }
}
