import Foundation

/// Keep paths, device identifiers, screenshots and raw logs out of the report.
struct Report: Codable {
    let schema: Int
    let date: Date
    let revision: String
    let cleanCheckout: Bool
    let operatingSystem: String
    let architecture: String
    let xcode: String
    let swift: String
    let proof: Proof
    /// Earlier schema 3 reports have no warning count. Only an empty list establishes zero.
    var runtimeWarningCount: Int?

    var warningNotice: String {
        guard let count = runtimeWarningCount else {
            return
                "XCODE  Runtime warning count unavailable. See the verification guide or original Xcode summary."
        }
        guard count > 0 else { return "XCODE  0 runtime warnings." }
        let noun = count == 1 ? "warning" : "warnings"
        return "XCODE  \(count) runtime \(noun). Inspect the original result bundle."
    }

    /// Compare the behavior from two separately collected runs of one build.
    /// Distinct dates reject accidental reuse. The manifests and collection
    /// records still need review to establish the origin of the two reports.
    func requireRepeat(of earlier: Report) throws {
        try earlier.requireProvenance()
        try requireProvenance()
        guard date > earlier.date else {
            throw Discrepancy("Supply two different reports in chronological order.")
        }
        guard revision == earlier.revision, operatingSystem == earlier.operatingSystem,
            architecture == earlier.architecture, xcode == earlier.xcode, swift == earlier.swift
        else {
            throw Discrepancy("Repeatability requires the same source revision, OS, architecture and tools.")
        }
        guard runtimeWarningCount != nil, earlier.runtimeWarningCount != nil else {
            throw Discrepancy("Review requires both Xcode runtime warning counts.")
        }
        guard proof == earlier.proof else {
            throw Discrepancy("The paired observations or separate probes changed between runs.")
        }
    }

    func requireProvenance() throws {
        if let runtimeWarningCount, runtimeWarningCount < 0 {
            throw Discrepancy("Invalid Xcode runtime warning count.")
        }
        guard schema == 3, cleanCheckout, revision.utf8.count == 40,
            revision.allSatisfy({ $0.isASCII && $0.isHexDigit }),
            [operatingSystem, architecture, xcode, swift].allSatisfy({ !$0.isEmpty })
        else {
            throw Discrepancy("Replay requires a version 3 report from a clean, recorded revision.")
        }
    }
}

extension Proof {
    /// Reconstruct the external observations from each workflow's recorded
    /// baseline and ordered changes. Never fill missing steps from the contract.
    func visibleRuns() throws -> [Run] {
        try scenarios.map { scenario in
            guard let baseline = baselines.first(where: { $0.workflow == scenario.workflow }),
                scenario.compared > 0,
                scenario.compared <= baseline.checks.count
            else {
                throw Discrepancy("Invalid recorded prefix for \(scenario.fault.rawValue).")
            }
            var run = Run(fault: scenario.fault)
            run.checks = baseline.checks.prefix(scenario.compared).map { step in
                scenario.differences.first { $0.key == step.key } ?? step
            }
            run.mouseDowns = scenario.visibleMouseDowns
            run.previewRoute = scenario.visiblePreviewRoute
            run.windowMouseDowns = scenario.visibleWindowMouseDowns
            run.pinMouseDowns = scenario.visiblePinMouseDowns
            run.visibleFill = scenario.visibleFill
            run.draftKeys = scenario.visibleDraftKeys
            run.prefilledField = scenario.visiblePrefilledField
            run.linkRoute = scenario.visibleLinkRoute
            run.revisionRoute = scenario.visibleRevisionRoute
            run.labelRoute = scenario.visibleLabelRoute
            run.historyRoute = scenario.visibleHistoryRoute
            run.alternateHistories = scenario.visibleAlternates
            if scenario.fault == .draftHealthy { run.menu = menuRoutingFault.visibleShortcut }
            if scenario.fault == .scheduleHealthy { run.nativeControls = nativeControls.visible }
            if scenario.fault == .archiveHealthy { run.undo = windowRoutingFault.visibleClick }
            if scenario.fault == .pickerHealthy {
                run.boundarySelection = pointerOnlyFault.afterMouseClick
                run.boundaryMouseDowns = pointerOnlyFault.visibleMouseDownsAfterProbe
                run.boundaryOutcome = pointerOnlyFault.openedRecordAfterProbe
            }
            return run
        }
    }

    func replay(hidden: [Run]) throws {
        // Rebuild and compare the complete proof, including route counters.
        // Redundant, duplicated or unknown deltas must never disappear silently.
        let rebuilt = try Proof(hidden: hidden, visible: visibleRuns())
        guard rebuilt == self else {
            throw Discrepancy("The recorded proof does not match its reconstructed observations.")
        }
    }
}
