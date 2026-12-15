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
    var warningSource: WarningEvidence.Source?
    var audit: ArchiveAudit?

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
        guard schema == earlier.schema, audit == earlier.audit, proof == earlier.proof else {
            throw Discrepancy("The paired observations or separate probes changed between runs.")
        }
    }

    /// Compare two independently repeated measurements of the same revision.
    static func requireDifferentRuntimes(_ reports: [Report]) throws {
        guard reports.count == 4 else {
            throw Discrepancy("Supply two chronological reports from each of two macOS versions.")
        }
        try reports[1].requireRepeat(of: reports[0])
        try reports[3].requireRepeat(of: reports[2])
        let first = reports[0]
        let second = reports[2]
        guard try first.macOSMajor() != second.macOSMajor() else {
            throw Discrepancy("Both pairs recorded the same macOS major version.")
        }
        guard first.revision == second.revision, first.architecture == second.architecture,
            first.xcode == second.xcode, first.swift == second.swift
        else {
            throw Discrepancy("Keep revision, architecture, Xcode and Swift constant across macOS versions.")
        }
        guard first.schema == second.schema, first.audit == second.audit, first.proof == second.proof else {
            throw Discrepancy("The paired observations or separate probes changed across macOS versions.")
        }
    }

    // compare.sh records sw_vers, independently of the SDK selected for the build.
    private func macOSMajor() throws -> Int {
        let format = /macOS ([1-9][0-9]*)\.[0-9]+(?:\.[0-9]+)? \([0-9]+[A-Za-z][A-Za-z0-9]+\)/
        guard let match = operatingSystem.wholeMatch(of: format), let major = Int(match.1) else {
            throw Discrepancy("Expected the macOS runtime version and build recorded by compare.sh.")
        }
        return major
    }

    private var stepper: StepperContract {
        StepperContract(
            operatingSystem: operatingSystem, architecture: architecture, xcode: xcode, swift: swift)
    }

    /// replay.sh requires the visible sources to match this checkout. Its
    /// driver always exports the audit, even if the warning count is unknown.
    func replayCurrent(hidden: [Run]) throws {
        guard schema == 4 else {
            throw Discrepancy("The current reference inputs require a version 4 report.")
        }
        try replay(hidden: hidden)
    }

    func replay(hidden: [Run]) throws {
        try requireProvenance()
        try proof.replay(hidden: hidden, stepper: stepper)
    }

    func requireProvenance() throws {
        if let runtimeWarningCount, runtimeWarningCount < 0 {
            throw Discrepancy("Invalid Xcode runtime warning count.")
        }
        guard schema == 3 || schema == 4, cleanCheckout, revision.utf8.count == 40,
            revision.allSatisfy({ $0.isASCII && $0.isHexDigit }),
            [operatingSystem, architecture, xcode, swift].allSatisfy({ !$0.isEmpty })
        else {
            throw Discrepancy("Replay requires a version 3 or 4 report from a clean, recorded revision.")
        }
        if schema == 4 {
            guard let audit, let warningSource else {
                throw Discrepancy("Missing collection controls.")
            }
            switch (warningSource, runtimeWarningCount) {
            case (.summary, .some), (.unavailable, nil): break
            case (.testResults, let n?) where n > 0 && xcode == "Xcode 26.3\nBuild version 17C529":
                break
            default: throw Discrepancy("Inconsistent source of the Xcode runtime warning count.")
            }
            try audit.validate(proof.visibleRuns())
        } else if audit != nil || warningSource != nil {
            throw Discrepancy("Unexpected collection controls in a historical report.")
        }
        guard proof.nativeControls.visible == expectedNativeControls(.visible, stepper: stepper) else {
            throw Discrepancy("Visible native controls disagree with the recorded environment.")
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
            run.shortcutRoute = scenario.visibleShortcutRoute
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

    func replay(hidden: [Run], stepper: StepperContract = .original) throws {
        // Rebuild and compare the complete proof, including route counters.
        // Redundant, duplicated or unknown deltas must never disappear silently.
        let rebuilt = try Proof(hidden: hidden, visible: visibleRuns(), stepper: stepper)
        guard rebuilt == self else {
            throw Discrepancy("The recorded proof does not match its reconstructed observations.")
        }
    }
}
