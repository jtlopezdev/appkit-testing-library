import Foundation
import Testing

struct RepeatabilityTests {
    @Test func compareTwoMacOSMajorsWithOneBuildAndTwoFreshReportsOnEach() throws {
        let proof = try Proof(hidden: simulated(.hidden), visible: simulated(.visible))
        let old = "macOS 15.7.1 (24G231)"
        let new = "macOS 26.3 (25D125)"
        func pair(
            _ os: String, revision: String = "a", arch: String = "arm64",
            xcode: String = "Xcode A", swift: String = "Swift B", evidence: Proof? = nil
        ) -> [Report] {
            [0, 1].map { i in
                Report(
                    schema: 3, date: Date(timeIntervalSince1970: TimeInterval(i)),
                    revision: String(repeating: revision, count: 40), cleanCheckout: true,
                    operatingSystem: os, architecture: arch, xcode: xcode, swift: swift,
                    proof: evidence ?? proof, runtimeWarningCount: i)
            }
        }
        let a = pair(old)
        let b = pair(new)
        try Report.requireDifferentRuntimes(a + b)
        try Report.requireDifferentRuntimes(b + a)
        for wrong in [
            [], a, a + [b[0]], a + b + b, a + a, a + pair("macOS 15.8 (24H1)"),
            [a[0], a[0]] + b, a + [b[1], b[0]], [a[0], b[0], a[1], b[1]],
            a + pair(new, revision: "b"), a + pair(new, arch: "x86_64"),
            a + pair(new, xcode: "Xcode B"), a + pair(new, swift: "Swift C"),
            a + pair("MacOSX26.3.sdk"), a + pair("macOS 26"), a + pair("macOS 26.3 ()"),
            a + pair("macOS 26.3 (25D125) extra"), pair("unrecorded") + b,
        ] {
            #expect(throws: Discrepancy.self) { try Report.requireDifferentRuntimes(wrong) }
        }

        // Matching per-OS pairs must also agree with one another on every probe.
        let data = try JSONEncoder().encode(proof)
        let changed = String(decoding: data, as: UTF8.self).replacingOccurrences(
            of: #""visiblePinMouseDowns":"1""#, with: #""visiblePinMouseDowns":"0""#)
        let altered = try JSONDecoder().decode(Proof.self, from: Data(changed.utf8))
        try #require(altered != proof)
        let divergent = pair(new, evidence: altered)
        try divergent[1].requireRepeat(of: divergent[0])
        #expect(throws: Discrepancy.self) { try Report.requireDifferentRuntimes(a + divergent) }
    }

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
