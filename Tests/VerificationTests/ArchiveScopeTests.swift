import Testing

struct ArchiveScopeTests {
    @Test func requireASingleExactOutOfWindowContainer() throws {
        let bar = AuditObservation(
            kind: .touchBar, identifier: "", emptyLabel: true, hit: true,
            descendants: 0, applicationBars: 1, windowBars: 0)
        let button = AuditObservation(
            kind: .button, identifier: "archiveAction", emptyLabel: true, hit: true,
            descendants: 0, applicationBars: 1, windowBars: 0)
        #expect(try WindowAudit([]).buttons(comparedWith: []) == "")
        #expect(try WindowAudit([bar]).buttons(comparedWith: [bar]) == "")
        #expect(try WindowAudit([button, bar]).buttons(comparedWith: [bar]) == "archiveAction")
        #expect(
            try WindowAudit([bar, button, button]).buttons(comparedWith: [bar])
                == "archiveAction,archiveAction")
        #expect(throws: WindowAudit.Mismatch.self) { try WindowAudit([button]).buttons(comparedWith: [bar]) }
        #expect(throws: WindowAudit.Mismatch.self) { try WindowAudit([bar]).buttons(comparedWith: []) }
        #expect(throws: WindowAudit.Mismatch.self) {
            try WindowAudit([bar, bar]).buttons(comparedWith: [bar])
        }
        #expect(throws: WindowAudit.Mismatch.self) {
            try WindowAudit([button]).buttons(comparedWith: [button])
        }
        #expect(throws: WindowAudit.Mismatch.self) { try WindowAudit([]).buttons(comparedWith: [bar, bar]) }

        let edits: [(inout AuditObservation) -> Void] = [
            { $0.kind = .button }, { $0.kind = .unknown }, { $0.identifier = "appBar" },
            { $0.emptyLabel = false }, { $0.hit = false }, { $0.descendants = 1 },
            { $0.applicationBars = 0 }, { $0.applicationBars = 2 }, { $0.windowBars = 1 },
        ]
        for edit in edits {
            var changed = bar
            edit(&changed)
            #expect(throws: WindowAudit.Mismatch.self) {
                try WindowAudit([changed]).buttons(comparedWith: [changed])
            }
            #expect(throws: WindowAudit.Mismatch.self) {
                try WindowAudit([changed]).buttons(comparedWith: [bar])
            }
        }
        var unnamed = button
        unnamed.identifier = ""
        #expect(throws: WindowAudit.Mismatch.self) {
            try WindowAudit([bar, unnamed]).buttons(comparedWith: [bar])
        }
    }
}

extension ArchiveScopeTests {
    @Test func rejectLostControlsAndMismatchedAuditReceipts() throws {
        let button = AuditObservation(
            kind: .button, identifier: "", emptyLabel: true, hit: true,
            descendants: 0, applicationBars: 1, windowBars: 0)
        var lost = button
        lost.identifier = "archiveAction"
        let bar = AuditObservation(
            kind: .touchBar, identifier: "", emptyLabel: true, hit: true,
            descendants: 0, applicationBars: 1, windowBars: 0)
        let runs = simulated(.visible)
        var receipt = ArchiveAudit(blank: [bar], anonymous: [button, bar])
        for run in runs where run.fault.workflow == .archive {
            receipt.record(run.fault, [bar])
            receipt.record(run.fault, run.fault == .lostArchiveLabel ? [bar, lost] : [bar])
        }
        try receipt.validate(runs)
        let mistakes: [(inout ArchiveAudit) -> Void] = [
            { $0.blank = [] }, { $0.anonymous = [bar] }, { $0.anonymous = [button, button, bar] },
            { $0.anonymous = [bar, lost] }, { $0.anonymous = [button] }, { $0.readings.removeLast() },
            { $0.readings.swapAt(0, 3) }, { $0.readings[0].issues.append(button) },
            { $0.readings[0].issues.append(lost) }, { $0.readings[0].issues.removeAll() },
            { $0.readings[0].issues.append(bar) }, { $0.readings.removeAll() },
        ]
        for change in mistakes {
            var bad = receipt
            change(&bad)
            #expect(throws: (any Error).self) { try bad.validate(runs) }
        }
        let index = try #require(receipt.readings.firstIndex { $0.issues.contains(lost) })
        let alteredButtons: [(inout AuditObservation) -> Void] = [
            { $0.hit = false }, { $0.descendants = 1 }, { $0.descendants = -1 },
            { $0.applicationBars = 0 }, { $0.applicationBars = 2 }, { $0.windowBars = 1 },
        ]
        for change in alteredButtons {
            var bad = receipt
            change(&bad.readings[index].issues[0])
            #expect(throws: (any Error).self) { try bad.validate(runs) }
        }
        var missing = receipt
        for index in missing.readings.indices { missing.readings[index].issues = [bar] }
        #expect(throws: (any Error).self) { try missing.validate(runs) }
    }
}
