import Foundation
import Testing

struct StepperContractTests {
    private let sequoia = "macOS 15.8.3 (24H241)"
    private let tahoe = "macOS 26.7.3 (25G342)"
    private let measured = StepperContract(
        operatingSystem: "macOS 15.8.3 (24H241)", architecture: "arm64",
        xcode: "Xcode 26.3\nBuild version 17C529",
        swift: "Apple Swift version 6.2.4 (swiftlang-6.2.4.1.4 clang-1700.6.4.2)")

    private func report(
        _ proof: Proof, os: String, arch: String = "arm64",
        xcode: String = "Xcode 26.3\nBuild version 17C529",
        swift: String = "Apple Swift version 6.2.4 (swiftlang-6.2.4.1.4 clang-1700.6.4.2)",
        time: TimeInterval = 1
    ) -> Report {
        Report(
            schema: 3, date: Date(timeIntervalSince1970: time), revision: String(repeating: "a", count: 40),
            cleanCheckout: true, operatingSystem: os, architecture: arch, xcode: xcode, swift: swift,
            proof: proof, runtimeWarningCount: 0)
    }

    @Test func theParentCannotUseTheRecordedTahoeReadingOnTheMeasuredSequoiaBuild() throws {
        let proof = try Proof(hidden: simulated(.hidden), visible: simulated(.visible))
        try #require(proof.nativeControls.visible.first == Check("stepper.hittable", "false"))
        try report(proof, os: tahoe).requireProvenance()
        #expect(throws: Discrepancy.self) { try report(proof, os: sequoia).requireProvenance() }
        #expect(throws: Discrepancy.self) {
            try compare(hidden: simulated(.hidden), visible: simulated(.visible), stepper: measured)
        }
    }

    private func measuredRuns() throws -> [Run] {
        var runs = simulated(.visible)
        let index = try #require(runs.firstIndex { $0.fault == .scheduleHealthy })
        runs[index].nativeControls?[0] = Check("stepper.hittable", "true")
        return runs
    }

    @Test func changingAnyEnvironmentFieldInvalidatesTheHittableParent() throws {
        let hidden = simulated(.hidden)
        let visible = try measuredRuns()
        let proof = try Proof(hidden: hidden, visible: visible, stepper: measured)
        #expect(try proof.visibleRuns() == visible)
        #expect(throws: Discrepancy.self) { try compare(hidden: hidden, visible: visible) }
        let first = report(proof, os: sequoia)
        let second = report(proof, os: sequoia, time: 2)
        let saved = try JSONDecoder().decode(Report.self, from: JSONEncoder().encode(first))
        try saved.replay(hidden: hidden)
        try second.requireRepeat(of: saved)
        for wrong in [
            report(proof, os: tahoe), report(proof, os: "macOS 15.8.3 (24H242)"),
            report(proof, os: "macOS 15.8.4 (24H241)"), report(proof, os: sequoia, arch: "x86_64"),
            report(proof, os: sequoia, xcode: "Xcode 26.3\nBuild version 17C530"),
            report(proof, os: sequoia, swift: "Apple Swift version 6.2.4"),
        ] {
            #expect(throws: Discrepancy.self) { try wrong.replay(hidden: hidden) }
        }
        // Preserve the actual observation. Two internally repeatable pairs can
        // still disagree across systems, even with every main check identical.
        let other = try Proof(hidden: hidden, visible: simulated(.visible))
        let a = report(other, os: tahoe)
        let b = report(other, os: tahoe, time: 2)
        try b.requireRepeat(of: a)
        #expect(proof.scenarios == other.scenarios)
        #expect(proof != other)
        #expect(throws: Discrepancy.self) { try Report.requireDifferentRuntimes([first, second, a, b]) }
    }

    @Test func everyNativeReadingRemainsMandatoryOnBothDrivers() throws {
        let hidden = simulated(.hidden)
        let visible = try measuredRuns()
        let i = try #require(visible.firstIndex { $0.fault == .scheduleHealthy })
        for lane in [Lane.hidden, .visible] {
            var runs = lane == .hidden ? hidden : visible
            let original = try #require(runs[i].nativeControls)
            #expect(original.count == (lane == .hidden ? 11 : 13))
            for j in original.indices {
                var changed = original
                let value = original[j].value == "true" ? "false" : "true"
                changed[j] = Check(original[j].key, value)
                runs[i].nativeControls = changed
                #expect(throws: Discrepancy.self) { try validate(runs, lane: lane, stepper: measured) }
                let lines = comparisonDiagnostics(runs, lane: lane, stepper: measured)
                #expect(lines.contains("DIAGNOSTIC  \(lane) scheduleHealthy native \(original[j].key)"))
            }
        }
    }

    @Test func bothChallengeSuitesUseTheSameMeasuredConfiguration() throws {
        let hidden = simulated(.hidden)
        let visible = try measuredRuns()
        var center = try #require(hidden.first { $0.fault == .orderHealthy })
        center.prefilledField = [
            Check("before", "seed"), Check("after", "seedx"), Check("mouseDowns", "0"),
        ]
        let full = ProcessInfo.processInfo.environment["APPKIT_TESTING_STRESS"] == "1"
        let positions = full ? hidden.reduce(0) { $0 + $1.checks.count } : Workflow.allCases.count
        let main = try challengeComparison(
            hidden: hidden, visible: visible, exhaustive: full, stepper: measured)
        #expect(main == 3 * (5 * positions + Fault.allCases.count - Workflow.allCases.count))
        let probes = try challengeProbes(
            hidden: hidden, visible: visible, center: center, exhaustive: full, stepper: measured)
        let expected =
            full
            ? ProbeCounts(fields: 21, hidden: 6488, visible: 6382, center: 251, unchangedSwaps: 23)
            : ProbeCounts(fields: 21, hidden: 58, visible: 58, center: 251)
        #expect(probes == expected)
        if full {
            print("MEASURE  Stepper parent hittable, rejected \(main) edits and \(probes.rejected) probes.")
        }
    }
}
