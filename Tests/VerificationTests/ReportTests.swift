import Foundation
import Testing

struct ReportTests {
    @Test func onlyOneCompletedUIRunCountsAsEvidence() throws {
        let success = UISummary(result: "Passed", totalTestCount: 1, passedTests: 1, failedTests: 0, skippedTests: 0, expectedFailures: 0)
        try success.check()
        for bad in [
            UISummary(result: "Passed", totalTestCount: 0, passedTests: 0, failedTests: 0, skippedTests: 0, expectedFailures: 0),
            UISummary(result: "Passed", totalTestCount: 1, passedTests: 0, failedTests: 0, skippedTests: 1, expectedFailures: 0),
            UISummary(result: "Failed", totalTestCount: 1, passedTests: 0, failedTests: 1, skippedTests: 0, expectedFailures: 0),
            UISummary(result: "Passed", totalTestCount: 1, passedTests: 1, failedTests: 0, skippedTests: 0, expectedFailures: 1),
        ] {
            #expect(throws: Discrepancy.self) { try bad.check() }
        }
    }

    @Test func aReportIncludesActualObservationsAndEveryDistinctDefect() throws {
        let all = Fault.allCases.map(expected)
        let proof = try Proof(hidden: all, visible: all)
        #expect(proof.scenarios.count == 11)
        #expect(proof.observationsPerDriver == all.flatMap(\.checks).count)
        #expect(proof.scenarios.first?.differences.isEmpty == true)
        #expect(proof.scenarios.dropFirst().allSatisfy { !$0.differences.isEmpty })
        #expect(proof.scenarios.last?.differences.map(\.key) == ["task.afterFocus", "notes.afterFocus"])
        #expect(throws: Discrepancy.self) { _ = try Proof(hidden: all, visible: []) }
    }
}
