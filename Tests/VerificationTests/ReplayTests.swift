import Foundation
import Testing

struct ReplayTests {
    @Test func drawingEvidenceRequiresEveryStageInOrderForTheActualAppearance() throws {
        let visible = simulated(.visible)
        let proof = try Proof(hidden: simulated(.hidden), visible: visible)
        var original: [ArchiveSample] = []
        for run in visible where run.fault.workflow == .archive {
            let colors = try #require(run.visibleFill)
            for (step, color) in zip(["initial", "outside", "click", "inside"], colors) {
                original.append(ArchiveSample(fault: run.fault, step: step, fill: color))
            }
        }
        func check(_ samples: [ArchiveSample], requested: String = "aqua") throws {
            let result = ArchiveDrawingResult(appearance: "aqua", samples: samples)
            try result.verify(against: proof, requested: requested)
        }
        try #require(original.count == 32)
        try check(original)
        #expect(throws: Discrepancy.self) { try check(original, requested: "darkAqua") }
        #expect(throws: Discrepancy.self) { try check([]) }
        for i in original.indices {
            let sample = original[i]
            var missing = original
            missing.remove(at: i)
            var duplicate = original
            duplicate.insert(sample, at: i)
            var swapped = original
            swapped.swapAt(i, (i + 1) % original.count)
            var changed = original
            changed[i] = ArchiveSample(
                fault: sample.fault, step: sample.step, fill: sample.fill == "blue" ? "light" : "blue")
            var wrongCase = original
            wrongCase[i] = ArchiveSample(fault: .healthy, step: sample.step, fill: sample.fill)
            for altered in [missing, duplicate, swapped, changed, wrongCase] {
                #expect(throws: Discrepancy.self) { try check(altered) }
            }
        }
        try check(original)
    }

    @Test func replayRejectsMissingStepperOrSegmentEffectsOnEitherSide() throws {
        let hidden = simulated(.hidden)
        let proof = try Proof(hidden: hidden, visible: simulated(.visible))
        let bytes = try JSONEncoder().encode(proof)
        let document = try #require(JSONSerialization.jsonObject(with: bytes) as? [String: Any])
        for lane in ["hidden", "visible"] {
            var body = document
            var controls = try #require(body["nativeControls"] as? [String: Any])
            controls[lane] = []
            body["nativeControls"] = controls
            let altered = try JSONSerialization.data(withJSONObject: body)
            let saved = try JSONDecoder().decode(Proof.self, from: altered)
            #expect(throws: Discrepancy.self) { try saved.replay(hidden: hidden) }
        }
    }

    @Test func replayRejectsAnAlteredHandlerOrWindowProbe() throws {
        let hidden = simulated(.hidden)
        let proof = try Proof(hidden: hidden, visible: simulated(.visible))
        let bytes = try JSONEncoder().encode(proof)
        let document = try #require(JSONSerialization.jsonObject(with: bytes) as? [String: Any])
        for (group, probe, key, value) in [
            ("pointerOnlyFault", "localHandlers", "selection", "none"),
            ("windowRoutingFault", "localHandlers", "route", "0 undo, 1 intercepted"),
            ("windowRoutingFault", "visibleClick", "result", "Restored Invoice"),
            ("menuRoutingFault", "localEquivalent", "effect", "0 responder, 0 menu"),
            ("menuRoutingFault", "visibleShortcut", "effect", "1 responder, 0 menu"),
        ] {
            var body = document
            var gap = try #require(body[group] as? [String: Any])
            var measurements = try #require(gap[probe] as? [String: Any])
            measurements[key] = value
            gap[probe] = measurements
            body[group] = gap
            let altered = try JSONSerialization.data(withJSONObject: body)
            let saved = try JSONDecoder().decode(Proof.self, from: altered)
            #expect(throws: Discrepancy.self) { try saved.replay(hidden: hidden) }
        }
    }

    @Test func reconstructsAllWorkflowsAndRejectsADifferentHiddenResult() throws {
        let hidden = simulated(.hidden)
        let visible = simulated(.visible)
        let proof = try Proof(hidden: hidden, visible: visible)
        let data = try JSONEncoder().encode(proof)
        let saved = try JSONDecoder().decode(Proof.self, from: data)
        #expect(try saved.visibleRuns() == visible)
        try saved.replay(hidden: hidden)
        var changed = hidden
        changed[0].checks[0] = Check("ready", "Not ready")
        #expect(throws: Discrepancy.self) { try saved.replay(hidden: changed) }
        #expect(throws: Discrepancy.self) { try saved.replay(hidden: visible) }
    }

    @Test func replayRequiresBothSidesOfEveryRecordedRoute() throws {
        let hidden = simulated(.hidden)
        let proof = try Proof(hidden: hidden, visible: simulated(.visible))
        let data = try JSONEncoder().encode(proof)
        let saved = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let original = try #require(saved["scenarios"] as? [[String: Any]])
        for (fault, name) in [
            (Fault.settingsHealthy, "PreviewRoute"), (.orderHealthy, "PrefilledField"),
            (.shortcutsHealthy, "LinkRoute"), (.galleryHealthy, "WindowMouseDowns"),
            (.revisionHealthy, "RevisionRoute"), (.labelHealthy, "LabelRoute"),
            (.rosterHealthy, "WindowMouseDowns"), (.historyHealthy, "HistoryRoute"),
            (.historyHealthy, "Alternates"),
        ] {
            let index = try #require(original.firstIndex { $0["fault"] as? String == fault.rawValue })
            for key in ["hidden" + name, "visible" + name] {
                var document = saved
                var scenarios = original
                try #require(scenarios[index].removeValue(forKey: key) != nil)
                document["scenarios"] = scenarios
                let bytes = try JSONSerialization.data(withJSONObject: document)
                let altered = try JSONDecoder().decode(Proof.self, from: bytes)
                #expect(throws: Discrepancy.self) { try altered.replay(hidden: hidden) }
            }
        }
    }

    @Test func invalidPrefixesAndExtraneousDeltasDoNotPassReplay() throws {
        let hidden = simulated(.hidden)
        let proof = try Proof(hidden: hidden, visible: simulated(.visible))
        let bytes = try JSONEncoder().encode(proof)
        let document = try #require(JSONSerialization.jsonObject(with: bytes) as? [String: Any])
        let original = try #require(document["scenarios"] as? [[String: Any]])
        let mutations: [(String, Any)] = [
            ("compared", -1), ("compared", 1000), ("compared", 0),
            ("workflow", "picker"), ("visibleMouseDowns", "0"), ("hiddenMouseDowns", "1"),
            ("differences", [["key": "extra", "value": "wrong"]]),
            ("differences", [["key": "ready", "value": "Ready"]]),
        ]
        for (key, value) in mutations {
            var body = document
            var scenarios = original
            scenarios[0][key] = value
            body["scenarios"] = scenarios
            let altered = try JSONSerialization.data(withJSONObject: body)
            let saved = try JSONDecoder().decode(Proof.self, from: altered)
            #expect(throws: Discrepancy.self) { try saved.replay(hidden: hidden) }
        }
    }

    @Test func incompleteProvenanceCannotBecomeAReference() throws {
        let proof = try Proof(hidden: simulated(.hidden), visible: simulated(.visible))
        func report(schema: Int, revision: String, clean: Bool) -> Report {
            Report(
                schema: schema, date: Date(timeIntervalSince1970: 0), revision: revision,
                cleanCheckout: clean,
                operatingSystem: "macOS", architecture: "arm64", xcode: "Xcode", swift: "Swift", proof: proof)
        }
        let revision = String(repeating: "a", count: 40)
        let valid = report(schema: 3, revision: revision, clean: true)
        try valid.requireProvenance()
        let data = try JSONEncoder().encode(valid)
        var body = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        body["runtimeWarningCount"] = -1
        let malformed = try JSONSerialization.data(withJSONObject: body)
        let negative = try JSONDecoder().decode(Report.self, from: malformed)
        #expect(throws: Discrepancy.self) { try negative.requireProvenance() }
        for invalid in [
            report(schema: 1, revision: revision, clean: true),
            report(schema: 3, revision: "unversioned", clean: true),
            report(schema: 3, revision: revision, clean: false),
        ] {
            #expect(throws: Discrepancy.self) { try invalid.requireProvenance() }
        }
    }
}
