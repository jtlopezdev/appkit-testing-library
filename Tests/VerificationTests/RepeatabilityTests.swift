import Foundation
import Testing

struct RepeatabilityTests {
    @Test func requireSeparateReportsFromOneCleanRevisionAndEnvironment() throws {
        let proof = try Proof(hidden: simulated(.hidden), visible: simulated(.visible))
        func report(
            time: TimeInterval = 2, revision: String = "a", clean: Bool = true, os: String = "A",
            arch: String = "arm64", xcode: String = "B", swift: String = "C", warnings: Int? = 1
        ) -> Report {
            Report(
                schema: 3, date: Date(timeIntervalSince1970: time),
                revision: String(repeating: revision, count: 40), cleanCheckout: clean,
                operatingSystem: os, architecture: arch, xcode: xcode, swift: swift,
                proof: proof, runtimeWarningCount: warnings)
        }
        let first = report(time: 1)
        let second = report()
        try second.requireRepeat(of: first)
        // Diagnostic counts are shown for separate review. Neither can be unknown.
        try report(warnings: 0).requireRepeat(of: first)
        for changed in [
            first, report(time: 0), report(revision: "b"), report(clean: false), report(os: "D"),
            report(arch: "x86_64"), report(xcode: "D"), report(swift: "D"), report(warnings: nil),
            report(warnings: -1),
        ] {
            #expect(throws: Discrepancy.self) { try changed.requireRepeat(of: first) }
        }
        for earlier in [report(time: 0, clean: false), report(time: 0, warnings: nil)] {
            #expect(throws: Discrepancy.self) { try second.requireRepeat(of: earlier) }
        }

        // Equal totals and equal main steps can still hide a different input route.
        let data = try JSONEncoder().encode(second)
        let altered = String(decoding: data, as: UTF8.self).replacingOccurrences(
            of: #""visiblePinMouseDowns":"1""#, with: #""visiblePinMouseDowns":"0""#)
        let other = try JSONDecoder().decode(Report.self, from: Data(altered.utf8))
        try #require(other.proof != first.proof)
        #expect(other.proof.observationsPerDriver == first.proof.observationsPerDriver)
        #expect(throws: Discrepancy.self) { try other.requireRepeat(of: first) }
    }
}
