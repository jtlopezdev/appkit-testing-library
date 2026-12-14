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

// Keep every route probe intact. Only ordered checkpoints change, and
// each comparison starts from the same two known-good inputs.
func challengeComparison(hidden: [Run], visible: [Run], exhaustive: Bool) throws -> Int {
    try compare(hidden: hidden, visible: visible)
    var count = 0
    for (index, run) in hidden.enumerated() {
        let fault = run.fault
        let baseline = fault.workflow.baseline

        func challenge(_ changed: [Check], _ change: String) throws {
            var local = hidden
            var external = visible
            local[index].checks = changed
            external[index].checks = changed

            func requireRejection(_ a: [Run], _ b: [Run], lane: Lane) throws {
                do {
                    try compare(hidden: a, visible: b)
                } catch let error as Discrepancy {
                    guard error.description.hasPrefix("\(lane) / \(fault.rawValue) ") else {
                        throw Discrepancy("The change to \(fault) failed for another reason. \(error)")
                    }
                    count += 1
                    return
                }
                throw Discrepancy("Accepted \(change) for \(fault) in the \(lane) trace.")
            }

            try requireRejection(local, visible, lane: .hidden)
            try requireRejection(hidden, external, lane: .visible)
            // Both report the same mistake. The hidden trace is checked first.
            try requireRejection(local, external, lane: .hidden)
        }

        if fault != baseline {
            guard let healthy = hidden.first(where: { $0.fault == baseline }) else {
                throw Discrepancy("Missing baseline for \(fault).")
            }
            try challenge(healthy.checks, "the healthy result")
        }
        for (offset, check) in run.checks.enumerated()
        where exhaustive || (fault == baseline && check.key == fault.workflow.sampledResult) {
            var changed = run.checks
            changed[offset] = Check(check.key, check.value == nil ? "" : nil)
            try challenge(changed, "changed presence at \(check.key)")
            changed[offset] = Check(check.key, (check.value ?? "") + "?")
            try challenge(changed, "an incorrect value at \(check.key)")
            changed[offset] = Check(check.key + "?", check.value)
            try challenge(changed, "a renamed \(check.key)")
            changed.remove(at: offset)
            try challenge(changed, "a missing \(check.key)")
            changed = run.checks
            changed.insert(check, at: offset)
            try challenge(changed, "a repeated \(check.key)")
        }
    }
    try compare(hidden: hidden, visible: visible)
    return count
}
