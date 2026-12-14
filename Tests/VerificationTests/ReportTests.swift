import Foundation
import Testing

struct ReportTests {
    @Test func theSettingsTraceMustSeparateTheExposedStateFromAnUnwrittenChange() throws {
        let proof = try Proof(hidden: simulated(.hidden), visible: simulated(.visible))
        let healthy = try #require(proof.baselines.first { $0.workflow == .settings })
        #expect(
            Array(healthy.checks.suffix(12)) == [
                Check("digest.initial.title", "Daily email"),
                Check("digest.initial.value", "0"),
                Check("digest.initial.native", "Off, 0 actions"),
                Check("digest.initial.saved", "Saved off, writes 0"),
                Check("digest.on.title", "Daily email"),
                Check("digest.on.value", "1"),
                Check("digest.on.native", "On, 1 action"),
                Check("digest.on.saved", "Saved on, writes 1"),
                Check("digest.off.title", "Daily email"),
                Check("digest.off.value", "0"),
                Check("digest.off.native", "Off, 2 actions"),
                Check("digest.off.saved", "Saved off, writes 2"),
            ])
        let stale = try #require(proof.scenarios.first { $0.fault == .staleDigestValue })
        #expect(stale.differences == [Check("digest.off.value", "1")])
        let missing = try #require(proof.scenarios.first { $0.fault == .missingDigestWrite })
        #expect(missing.differences == [Check("digest.off.saved", "Saved on, writes 1")])
    }

    private let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    @Test func oneResultPerWorkflowWouldMissRealDifferences() throws {
        let proof = try Proof(hidden: simulated(.hidden), visible: simulated(.visible))
        let review = try proof.singleResultReview()
        #expect(review.changed.count == 68)
        #expect(review.unchanged.count == 48)
        #expect(review.unreached == [.renamed, .wrongRole, .hidden, .duplicate, .disabled])
        #expect(review.unchanged.contains(.missedLineStart))
        #expect(review.unchanged.contains(.lateWarning))
        #expect(review.changed.contains(.staleContactID))
        #expect(Set(review.changed + review.unchanged + review.unreached).count == 121)
        // Independently recompute the classifications from the reconstructed
        // traces, including stops before the result key.
        let runs = try proof.visibleRuns()
        var earlierOnly: [Fault] = []
        var laterOnly: [Fault] = []
        var both: [Fault] = []
        var singleDifferenceWithMatchingResult = 0
        let guide = try String(
            contentsOf: root.appendingPathComponent("Verification/README.md"), encoding: .utf8)
        for workflow in Workflow.allCases {
            let key = workflow.sampledResult
            let healthy = try #require(runs.first { $0.fault == workflow.baseline })
            let exemplar = try #require(healthy.checks.first { $0.key == key })
            let faults = runs.filter { $0.fault.workflow == workflow && $0.fault != workflow.baseline }
            for run in faults {
                guard let index = run.checks.firstIndex(where: { $0.key == key }) else {
                    #expect(review.unreached.contains(run.fault))
                    continue
                }
                if run.checks[index] != exemplar {
                    #expect(review.changed.contains(run.fault))
                    continue
                }
                #expect(review.unchanged.contains(run.fault))
                let mismatches = run.checks.indices.filter { run.checks[$0] != healthy.checks[$0] }
                if mismatches.count == 1 { singleDifferenceWithMatchingResult += 1 }
                if try #require(mismatches.last) < index {
                    earlierOnly.append(run.fault)
                } else if try #require(mismatches.first) > index {
                    laterOnly.append(run.fault)
                } else {
                    both.append(run.fault)
                }
            }
            let counts = [review.changed, review.unchanged, review.unreached].map { list in
                String(list.filter { $0.workflow == workflow }.count)
            }
            let row = "| `\(key)` | " + counts.joined(separator: " | ") + " |"
            let documented = guide.contains(row)
            #expect(documented, "Missing result summary for \(workflow) \(row)")
        }
        #expect(earlierOnly.count == 40)
        #expect(earlierOnly.contains(.silentRejection))
        #expect(
            laterOnly == [
                .wrongFocus, .staleDigestValue, .missingDigestWrite, .lostArchiveLabel, .staleStock,
            ])
        #expect(both == [.stuckHighlight, .stalePartBadge, .staleShiftDisplay])
        #expect(Set(earlierOnly + laterOnly + both) == Set(review.unchanged))
        #expect(singleDifferenceWithMatchingResult == 20)
    }

    @Test func advertisedWorkflowCountsStayInSyncWithTheContract() throws {
        struct Inventory: Decodable {
            struct Comparison: Decodable {
                let scenarios: Int
                let injectedFaults: Int
                let observationsPerDriver: Int
                let visibleLaunches: Int
                let additionalEditorRuns: Int
                let additionalEditorObservationsPerDriver: Int
                let textKit2HistoryDifferences: Int
            }
            let pairedWorkflows: [String]
            let visibleExamples: [String]
            let pairedEvidence: Comparison
        }
        let data = try Data(contentsOf: root.appendingPathComponent("capabilities.json"))
        let inventory = try JSONDecoder().decode(Inventory.self, from: data)
        let workflows = Workflow.allCases
        let scenarios = Fault.allCases.map(expected)
        #expect(inventory.pairedWorkflows.count == workflows.count)
        #expect(Set(inventory.visibleExamples).count == workflows.count)
        let summary = inventory.pairedEvidence
        #expect(summary.scenarios == scenarios.count)
        #expect(summary.injectedFaults == scenarios.count - workflows.count)
        #expect(summary.observationsPerDriver == scenarios.flatMap(\.checks).count)
        let hidden = simulated(.hidden).flatMap { $0.alternateHistories ?? [] }
        let visible = simulated(.visible).flatMap { $0.alternateHistories ?? [] }
        #expect(summary.visibleLaunches == scenarios.count + visible.count)
        #expect(summary.additionalEditorRuns == visible.count)
        #expect(summary.additionalEditorObservationsPerDriver == visible.flatMap(\.checks).count)
        let differences = zip(hidden, visible).reduce(0) { total, pair in
            guard pair.0.mode == .textKit2 || pair.0.mode == .omitRefresh2 else { return total }
            return total + zip(pair.0.checks, pair.1.checks).filter { $0 != $1 }.count
        }
        #expect(summary.textKit2HistoryDifferences == differences)
        let guide = try String(
            contentsOf: root.appendingPathComponent("Verification/README.md"), encoding: .utf8)
        for (name, workflow) in zip(inventory.pairedWorkflows, workflows) {
            let results = scenarios.filter { $0.fault.workflow == workflow }
            let healthy = expected(workflow.baseline).checks.count
            let total = results.flatMap(\.checks).count
            let line = try #require(guide.split(separator: "\n").first { $0.contains("[\(name)]") })
            #expect(line.hasSuffix("| \(healthy) | \(results.count - 1) | \(total) |"))
        }
    }

    @Test func theStuckHighlightNeedsVisiblePixelEvidenceAtEveryStep() throws {
        let proof = try Proof(hidden: simulated(.hidden), visible: simulated(.visible))
        let bytes = try JSONEncoder().encode(proof)
        let document = try #require(JSONSerialization.jsonObject(with: bytes) as? [String: Any])
        let scenarios = try #require(document["scenarios"] as? [[String: Any]])
        for scenario in scenarios where scenario["workflow"] as? String == "archive" {
            let fill = try #require(scenario["visibleFill"] as? [String])
            let stuck = scenario["fault"] as? String == "stuckHighlight"
            #expect(
                fill == (stuck ? ["light", "blue", "blue", "blue"] : Array(repeating: "light", count: 4)))
        }
    }

    @Test func anUnreadableWarningListCannotPassAsAValidSummary() throws {
        let data = try summaryData(warnings: "unrecognized format")
        #expect(throws: DecodingError.self) { _ = try JSONDecoder().decode(UISummary.self, from: data) }
        let missingType = try summaryData(warnings: [["message": "unrecognized entry"]])
        #expect(throws: DecodingError.self) {
            _ = try JSONDecoder().decode(UISummary.self, from: missingType)
        }
    }

    @Test func onlyAnExplicitlyEmptyListMeansNoRuntimeWarnings() throws {
        let proof = try Proof(hidden: simulated(.hidden), visible: simulated(.visible))
        let warning = ["issueType": "Runtime Warning", "message": "sensitive diagnostic"]
        let cases: [([[String: String]]?, Int?, String)] = [
            (nil, nil, "count unavailable"), ([], 0, "0 runtime warnings."),
            ([warning], 1, "1 runtime warning."), ([warning, warning], 2, "2 runtime warnings."),
        ]
        for (entries, count, notice) in cases {
            let data = try summaryData(warnings: entries)
            let summary = try JSONDecoder().decode(UISummary.self, from: data)
            try summary.check()
            let report = Report(
                schema: 3, date: Date(timeIntervalSince1970: 0),
                revision: String(repeating: "a", count: 40), cleanCheckout: true,
                operatingSystem: "macOS", architecture: "arm64", xcode: "Xcode", swift: "Swift",
                proof: proof, runtimeWarningCount: summary.runtimeWarnings?.count)
            let saved = try JSONEncoder().encode(report)
            #expect(!String(decoding: saved, as: UTF8.self).contains("sensitive diagnostic"))
            let decoded = try JSONDecoder().decode(Report.self, from: saved)
            try decoded.requireProvenance()
            #expect(decoded.runtimeWarningCount == count)
            #expect(decoded.warningNotice.contains(notice))
            #expect(decoded.proof == proof)
        }
    }

    private func summaryData(warnings: Any?) throws -> Data {
        var summary: [String: Any] = [
            "result": "Passed", "totalTestCount": 1, "passedTests": 1, "failedTests": 0,
            "skippedTests": 0, "expectedFailures": 0,
        ]
        summary["runtimeWarnings"] = warnings
        return try JSONSerialization.data(withJSONObject: summary)
    }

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
        #expect(proof.scenarios.count == 138)
        #expect(proof.observationsPerDriver == 5130)
        let label = try #require(proof.scenarios.first { $0.fault.rawValue == "lostArchiveLabel" })
        #expect(
            label.differences == [
                Check("archive.finalCount", "0"), Check("names.after", "archiveAction"),
            ])
        #expect(
            proof.baselines.map(\.workflow.rawValue) == [
                "form", "picker", "settings", "archive", "draft", "transfer", "schedule", "order",
                "shortcuts", "directory", "gallery", "revision", "label", "estimate", "inventory", "history",
                "roster",
            ])
        #expect(
            proof.baselines.map(\.checks) == Workflow.allCases.map { expected($0.baseline).checks })
        let late = try #require(proof.scenarios.first { $0.fault == .lateWarning })
        #expect(late.differences.map(\.key) == ["warning.observed", "warning.finalCount"])
        let stale = try #require(proof.scenarios.first { $0.fault == .staleLevel })
        #expect(stale.differences == [Check("level.lastEffect", "Level 6, change 2")])
        #expect(proof.pointerOnlyFault.afterAccessibilityPress == "none")
        #expect(proof.pointerOnlyFault.afterMouseClick == "0")
        #expect(proof.observationsPerDriver == all.flatMap(\.checks).count)
        #expect(proof.scenarios.first?.differences.isEmpty == true)
        #expect(
            proof.scenarios.filter { $0.differences.isEmpty }.map(\.fault)
                == Workflow.allCases.map(\.baseline))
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
