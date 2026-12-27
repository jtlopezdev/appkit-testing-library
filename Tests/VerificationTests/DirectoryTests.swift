import AppKit
import AppKitTesting
import Testing

struct DirectoryTests {
    @MainActor @Test(arguments: [Fault.directoryHealthy, .staleContactID])
    func stableFocusAndIdenticalRowsCanHideAChangedContact(_ fault: Fault) async throws {
        let host = try AppKitHost(DirectoryPane(fault: fault), size: DirectoryPane.size)
        defer { host.close() }
        let field = try host.searchField("Find contact")
        try field.focus()
        let typing = try field.watchFocus()
        let completed = host.byRole(.staticText, identifier: "completed")
        try field.typePrintableASCII("al")
        _ = try await completed.wait { $0.value == "1" }
        try typing.verify()
        let contacts = try host.byRole(.table, name: "Contacts").exactlyOne()
        try contacts.focus()
        try host.pressKey(.downArrow)
        let focus = try contacts.watchFocus()
        func verifyRows() throws {
            let snapshot = try contacts.tableSnapshot
            #expect(snapshot.axSelectedRowIndexes == [1])
            #expect(snapshot.nativeSelectedRowIndexes == [1])
            #expect(snapshot.visibleRows.map(\.staticTexts) == [["Alex", "Home"], ["Alex", "Work"]])
        }
        try verifyRows()
        try host.button("Preview contact").press(requiringCenterHit: true)
        _ = try await completed.wait { $0.value == "2" }
        try focus.verify()
        try verifyRows()
        #expect(try host.byRole(.staticText, identifier: "preview").read().value == "Preview T7")
        try host.button("Open contact").press(requiringCenterHit: true)
        let opened = try host.byRole(.staticText, identifier: "opened").read().value
        #expect(opened == (fault == .directoryHealthy ? "Opened 1 T7" : "Opened 1 Z9"))
        try host.checkIsolation()
    }

    @MainActor @Test func searchReplyMountsACompletePage() async throws {
        let directory = DirectoryPane(fault: .directoryHealthy)
        let host = try AppKitHost(directory, size: DirectoryPane.size)
        defer { host.close() }
        try host.byRole(.textField, name: "Find contact").exactlyOne().focus()
        try host.typePrintableASCII("al")
        let snapshot = try await host.byRole(.table, name: "Contacts").waitForTable { $0.nativeRowCount > 0 }
        #expect(snapshot.axRowCount == snapshot.nativeRowCount)
        #expect(snapshot.axSelectedRowIndexes == snapshot.nativeSelectedRowIndexes)
        #expect(snapshot.nativeSelectedRowIndexes == [0])
        #expect(snapshot.visibleRows.map(\.isFullyVisible) == [true, true])
        #expect(snapshot.visibleRows.map(\.staticTexts) == [["Alex", "Home"], ["Alex", "Work"]])
        try host.checkIsolation()
    }

    @Test func contactsAreReadBeforeAndAfterTheSlowReply() throws {
        let runs = Fault.allCases.filter { $0.workflow == .directory }.map(expected)
        #expect(runs.count == 7)
        let healthy = try #require(runs.first)
        let keys = [
            "directory.ready", "search.count", "contacts.count", "preview.count", "open.count",
            "pending.query", "pending.rows", "pending.names", "pending.selection", "pending.status",
            "pending.requests", "pending.delivery",
            "latest.query", "latest.rows", "latest.names", "latest.selection", "latest.status",
            "latest.requests", "latest.delivery",
            "chosen.query", "chosen.rows", "chosen.names", "chosen.selection", "chosen.status",
            "chosen.preview",
            "late.query", "late.rows", "late.names", "late.selection", "late.status",
            "late.requests", "late.delivery", "late.preview", "late.outcome", "contact.open",
            "open.selection",
        ]
        #expect(runs.allSatisfy { $0.checks.map(\.key) == keys })
        #expect(healthy.checks.contains(Check("pending.rows", "0")))
        #expect(healthy.checks.contains(Check("latest.delivery", "2 al")))
        #expect(healthy.checks.contains(Check("late.delivery", "2 al, 1 a")))
        #expect(healthy.checks.contains(Check("chosen.selection", "1")))
        #expect(healthy.checks.contains(Check("late.selection", "1")))
        #expect(healthy.checks.contains(Check("late.preview", "Preview T7")))
        #expect(healthy.checks.contains(Check("contact.open", "Opened 1 T7")))
    }

    @Test func aStaleIdentifierCanHideBehindCorrectRowsAndSelection() throws {
        let hidden = simulated(.hidden)
        let visible = simulated(.visible)
        let index = try #require(hidden.firstIndex { $0.fault == .staleContactID })
        let healthy = try #require(hidden.first { $0.fault == .directoryHealthy })
        let actual = hidden[index].checks
        let differences = zip(healthy.checks, actual).compactMap { $0 == $1 ? nil : $1 }
        #expect(differences == [Check("contact.open", "Opened 1 Z9")])
        var local = hidden
        var external = visible
        local[index].checks = healthy.checks
        external[index].checks = healthy.checks
        #expect(throws: Discrepancy.self) { try compare(hidden: local, visible: external) }
    }
}
