import Foundation
import Testing

struct CollectionTests {
    private let tools = "Xcode 26.3\nBuild version 17C529"

    @Test func currentInputsRejectAReportDowngradedToAvoidCollectionControls() throws {
        let hidden = simulated(.hidden)
        let proof = try Proof(hidden: hidden, visible: simulated(.visible))
        let stripped = Report(
            schema: 3, date: Date(), revision: String(repeating: "a", count: 40), cleanCheckout: true,
            operatingSystem: "macOS 26.7.3 (25G342)", architecture: "arm64", xcode: tools, swift: "Swift",
            proof: proof, runtimeWarningCount: 1)
        try stripped.replay(hidden: hidden)
        #expect(throws: Discrepancy.self) { try stripped.replayCurrent(hidden: hidden) }
    }

    @Test func requireWarningOriginAndExplicitCounts() throws {
        let positive = try WarningEvidence(summaryCount: nil, corroborated: "1", xcode: tools)
        #expect(positive.source == .testResults)
        #expect(positive.count == 1)
        let none = try WarningEvidence(summaryCount: 0, corroborated: "", xcode: tools)
        #expect(none.source == .summary)
        #expect(none.count == 0)
        let unavailable = try WarningEvidence(summaryCount: nil, corroborated: "", xcode: tools)
        #expect(unavailable.source == .unavailable)
        #expect(unavailable.count == nil)
        for invalid in ["0", "-1", " 1", "01", "1\n", "unknown"] {
            #expect(throws: Discrepancy.self) {
                _ = try WarningEvidence(summaryCount: nil, corroborated: invalid, xcode: tools)
            }
        }
        #expect(throws: Discrepancy.self) {
            _ = try WarningEvidence(summaryCount: nil, corroborated: "1", xcode: "Xcode 27.2")
        }
        #expect(throws: Discrepancy.self) {
            _ = try WarningEvidence(summaryCount: 1, corroborated: "2", xcode: tools)
        }
    }

    @Test func rejectMissingOrForgedControlsAndWarningEvidenceDuringReplay() throws {
        let hidden = simulated(.hidden)
        let visible = simulated(.visible)
        let proof = try Proof(hidden: hidden, visible: visible)
        let button = AuditObservation(
            kind: .button, identifier: "", emptyLabel: true, hit: true, descendants: 0,
            applicationBars: 0, windowBars: 0)
        var lost = button
        lost.identifier = "archiveAction"
        var audit = ArchiveAudit(blank: [], anonymous: [button])
        for run in visible where run.fault.workflow == .archive {
            audit.record(run.fault, [])
            audit.record(run.fault, run.fault == .lostArchiveLabel ? [lost] : [])
        }
        var report = Report(
            schema: 4, date: Date(), revision: String(repeating: "a", count: 40), cleanCheckout: true,
            operatingSystem: "macOS 26.7.3 (25G342)", architecture: "arm64", xcode: tools, swift: "Swift",
            proof: proof, runtimeWarningCount: 1)
        #expect(throws: Discrepancy.self) { try report.replay(hidden: hidden) }
        report.audit = audit
        #expect(throws: Discrepancy.self) { try report.replay(hidden: hidden) }
        report.warningSource = .testResults
        let saved = try JSONDecoder().decode(Report.self, from: JSONEncoder().encode(report))
        try saved.replayCurrent(hidden: hidden)
        report.runtimeWarningCount = 0
        #expect(throws: Discrepancy.self) { try report.replay(hidden: hidden) }
        report = saved
        report.audit?.readings.removeLast()
        #expect(throws: Discrepancy.self) { try report.replay(hidden: hidden) }
        report = saved
        report.warningSource = .unavailable
        #expect(throws: Discrepancy.self) { try report.replay(hidden: hidden) }
    }
}
