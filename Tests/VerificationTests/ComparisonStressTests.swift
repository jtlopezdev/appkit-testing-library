import Foundation
import Testing

/// Exercise the validator independently of the app. Simulated inputs let
/// this test run even when a changed reference app needs new visible evidence.
struct ComparisonStressTests {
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
