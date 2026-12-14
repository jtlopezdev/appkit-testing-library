import Foundation
import Testing

/// Exercise the validator independently of the app. Simulated inputs let
/// this test run even when a changed reference app needs new visible evidence.
struct ComparisonStressTests {
    @Test func supportingObservationsCannotDisappearBehindTheMainChecks() throws {
        let full = ProcessInfo.processInfo.environment["APPKIT_TESTING_STRESS"] == "1"
        let hidden = simulated(.hidden)
        let visible = simulated(.visible)
        var center = try #require(hidden.first { $0.fault == .orderHealthy })
        center.prefilledField = [
            Check("before", "seed"), Check("after", "seedx"), Check("mouseDowns", "0"),
        ]
        let expected =
            full
            ? ProbeCounts(fields: 21, hidden: 6488, visible: 6382, center: 251, unchangedSwaps: 23)
            : ProbeCounts(fields: 21, hidden: 58, visible: 58, center: 251)
        let counts = try challengeProbes(hidden: hidden, visible: visible, center: center, exhaustive: full)
        #expect(counts == expected)
        print(
            "MEASURE  \(counts.rejected) rejected probe changes. \(counts.unchangedSwaps) swaps had no effect."
        )
    }

    @Test func matchingMistakesCannotPassAsAgreement() throws {
        let full = ProcessInfo.processInfo.environment["APPKIT_TESTING_STRESS"] == "1"
        let hidden = simulated(.hidden)
        let visible = simulated(.visible)
        let count = try challengeComparison(hidden: hidden, visible: visible, exhaustive: full)
        let checkpoints = full ? hidden.reduce(0) { $0 + $1.checks.count } : Workflow.allCases.count
        let faults = Fault.allCases.count - Workflow.allCases.count
        #expect(count == 3 * (5 * checkpoints + faults))
        print("MEASURE  \(count) rejected comparisons across \(checkpoints) checkpoints and \(faults) faults")
    }
}
