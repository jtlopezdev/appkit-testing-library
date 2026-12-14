import Foundation
import Testing

struct ReportTests {
    @Test func onlyOneCompletedUIRunCountsAsEvidence() throws {
        let success = UISummary(
            result: "Passed", totalTestCount: 1, passedTests: 1, failedTests: 0, skippedTests: 0,
            expectedFailures: 0)
        try success.check()
        for bad in [
            UISummary(
                result: "Passed", totalTestCount: 0, passedTests: 0, failedTests: 0, skippedTests: 0,
                expectedFailures: 0),
            UISummary(
                result: "Passed", totalTestCount: 1, passedTests: 0, failedTests: 0, skippedTests: 1,
                expectedFailures: 0),
            UISummary(
                result: "Failed", totalTestCount: 1, passedTests: 0, failedTests: 1, skippedTests: 0,
                expectedFailures: 0),
            UISummary(
                result: "Passed", totalTestCount: 1, passedTests: 1, failedTests: 0, skippedTests: 0,
                expectedFailures: 1),
        ] {
            #expect(throws: Discrepancy.self) { try bad.check() }
        }
    }

    @Test func aReportIncludesActualObservationsAndEveryDistinctDefect() throws {
        let all = simulated(.hidden)
        let proof = try Proof(hidden: all, visible: simulated(.visible))
        #expect(proof.scenarios.count == 20)
        #expect(proof.observationsPerDriver == 537)
        #expect(proof.baselines.map(\.workflow) == [.form, .picker])
        #expect(
            proof.baselines.map(\.checks) == [expected(.healthy).checks, expected(.pickerHealthy).checks])
        #expect(proof.pointerOnlyFault.afterAccessibilityPress == "none")
        #expect(proof.pointerOnlyFault.afterMouseClick == "0")
        #expect(proof.observationsPerDriver == all.flatMap(\.checks).count)
        #expect(proof.scenarios.first?.differences.isEmpty == true)
        #expect(proof.scenarios.filter { $0.differences.isEmpty }.map(\.fault) == [.healthy, .pickerHealthy])
        #expect(
            proof.scenarios.first { $0.fault == .wrongFocus }?.differences.map(\.key) == [
                "task.afterFocus", "notes.afterFocus", "task.backTab", "notes.backTab", "task.tab",
                "notes.tab", "details.initial", "details.return", "details.complete",
            ])
        #expect(throws: Discrepancy.self) { _ = try Proof(hidden: all, visible: []) }
    }
}

extension ReportTests {
    @Test func acceptsOneNamedAttachmentFromTheExpectedTestOnly() throws {
        let good = UIManifest.Attachment(
            exportedFileName: "visible.json", suggestedHumanReadableName: "visible-observations_0.json",
            isAssociatedWithFailure: false
        )
        let entry = UIManifest(testIdentifier: "VisibleDriver/testVisibleObservations()", attachments: [good])
        #expect(try UIManifest.file(from: [entry]) == "visible.json")
        for bad in [
            [], [entry, entry], [UIManifest(testIdentifier: "Unrelated/test()", attachments: [good])],
        ] {
            #expect(throws: Discrepancy.self) { try UIManifest.file(from: bad) }
        }
        for path in ["../stale.json", "/other.json", "wrong.png"] {
            let invalid = UIManifest.Attachment(
                exportedFileName: path, suggestedHumanReadableName: good.suggestedHumanReadableName,
                isAssociatedWithFailure: false
            )
            let manifest = UIManifest(testIdentifier: entry.testIdentifier, attachments: [invalid])
            #expect(throws: Discrepancy.self) { try UIManifest.file(from: [manifest]) }
        }
    }
}
