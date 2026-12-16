import Foundation
import Testing

struct CompatibilityTests {
    private func recordings(_ os: Int, earlier: Bool = false) throws -> [Report] {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Verification/Evidence")
        let folder = earlier ? root : root.appendingPathComponent("f70d386")
        let files = try FileManager.default.contentsOfDirectory(atPath: folder.path)
            .filter { $0.hasPrefix("macos-\(os).") && $0.hasSuffix(".json") }.sorted()
        try #require(files.count == 2)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try files.map { file in
            try decoder.decode(Report.self, from: Data(contentsOf: folder.appendingPathComponent(file)))
        }
    }

    @Test func eachRevisionMatchesTheContractWhileStrictComparisonStillRefusesEveryPair() throws {
        let hidden = simulated(.hidden)
        var samples: [CompatibilitySample] = []
        for earlier in [true, false] {
            let pairs = try [15, 26, 27].map { try recordings($0, earlier: earlier) }
            let checked = try pairs.map { try $0.map { try CompatibilitySample($0, hidden: hidden) } }
            samples += checked.flatMap { $0 }
            for (i, j) in [(0, 1), (0, 2), (1, 2)] {
                let result = try CompatibilitySample.compare(checked[i] + checked[j])
                #expect(result.observations == 5165)
                #expect(result.warningCountsAvailable == (i != 0))
                #expect(result.matchingTools == (j != 2))
                _ = try CompatibilitySample.compare(checked[j] + checked[i])
                #expect(throws: Discrepancy.self) { try Report.requireDifferentRuntimes(pairs[i] + pairs[j]) }
            }
        }
        #expect(try CompatibilitySample.matrix(samples).count == 6)
        #expect(throws: Discrepancy.self) { try CompatibilitySample.matrix(Array(samples.dropLast())) }
        #expect(throws: Discrepancy.self) { try CompatibilitySample.matrix(samples + samples) }
    }

    @Test func rejectMissingRepeatedReversedAndMixedMeasurements() throws {
        let hidden = simulated(.hidden)
        func pair(_ os: Int, earlier: Bool = false) throws -> [CompatibilitySample] {
            try recordings(os, earlier: earlier).map { try CompatibilitySample($0, hidden: hidden) }
        }
        let a = try pair(15)
        let b = try pair(26)
        let older = try pair(26, earlier: true)
        for wrong in [
            [], a, a + [b[0]], a + a, a + b + b, a + older, a + [older[0], b[1]],
            [a[0], a[0]] + b, a + [b[1], b[0]], [a[0], b[0], a[1], b[1]],
        ] {
            #expect(throws: Discrepancy.self) { try CompatibilitySample.compare(wrong) }
        }
    }

    @Test func parentHitDifferencesCannotPermitQuietActivation() throws {
        var hidden = simulated(.hidden)
        let index = try #require(hidden.firstIndex { $0.fault == .scheduleHealthy })
        try #require(hidden[index].nativeControls?.first == Check("increment", "unsupported"))
        hidden[index].nativeControls?[0] = Check("increment", "allowed")
        for os in [15, 26, 27] {
            let report = try recordings(os)[0]
            #expect(throws: Discrepancy.self) { try CompatibilitySample(report, hidden: hidden) }
        }
    }

    @Test func aValidAuditFromAnotherPlatformOrInAnotherOrderIsStillWrong() throws {
        let hidden = simulated(.hidden)
        let a = try recordings(26)[0]
        let b = try recordings(27)[0]
        var reversed = try #require(a.audit)
        let index = try #require(reversed.readings.firstIndex { $0.issues.count == 2 })
        reversed.readings[index].issues.reverse()
        for (source, audit) in [(a, b.audit), (b, a.audit), (a, reversed)] {
            var changed = source
            changed.audit = audit
            // A within-run blank control is insufficient to establish cross-OS behavior.
            try changed.replayCurrent(hidden: hidden)
            #expect(throws: Discrepancy.self) { try CompatibilitySample(changed, hidden: hidden) }
        }
    }

    @Test func unknownPlatformsCannotInheritExceptionsAndTheMatrixPinsBothRevisions() throws {
        let hidden = simulated(.hidden)
        func replacing(
            _ r: Report, revision: String? = nil, os: String? = nil, architecture: String? = nil,
            xcode: String? = nil, swift: String? = nil
        ) -> Report {
            Report(
                schema: r.schema, date: r.date, revision: revision ?? r.revision, cleanCheckout: true,
                operatingSystem: os ?? r.operatingSystem, architecture: architecture ?? r.architecture,
                xcode: xcode ?? r.xcode, swift: swift ?? r.swift, proof: r.proof,
                runtimeWarningCount: r.runtimeWarningCount, warningSource: r.warningSource, audit: r.audit)
        }
        var matrix: [CompatibilitySample] = []
        for os in [15, 26, 27] {
            let pair = try recordings(os)
            let first = pair[0]
            for wrong in [
                replacing(first, os: "macOS \(os).9.9 (99A123)"), replacing(first, architecture: "x86_64"),
                replacing(first, xcode: first.xcode + "a"), replacing(first, swift: first.swift + "a"),
            ] {
                #expect(throws: Discrepancy.self) { try CompatibilitySample(wrong, hidden: hidden) }
            }
            let relabeled = pair.map { replacing($0, revision: String(repeating: "e", count: 40)) }
            matrix += try (pair + relabeled).map { try CompatibilitySample($0, hidden: hidden) }
        }
        #expect(throws: Discrepancy.self) { try CompatibilitySample.matrix(matrix) }
    }

    @Test func warningEvidenceCannotBeReclassifiedOrSilentlyDropped() throws {
        let hidden = simulated(.hidden)
        for (os, source, count) in [
            (15, WarningEvidence.Source.summary, 0 as Int?), (26, .summary, 1),
            (26, .testResults, 2), (27, .unavailable, nil), (27, .summary, 0),
        ] {
            var changed = try recordings(os)[0]
            changed.warningSource = source
            changed.runtimeWarningCount = count
            try changed.requireProvenance()
            #expect(throws: Discrepancy.self) { try CompatibilitySample(changed, hidden: hidden) }
        }
    }
}
