struct UISummary: Decodable {
    // Xcode messages can contain machine-specific paths. Decode only the type.
    struct Warning: Decodable {
        let issueType: String
    }

    let result: String
    let totalTestCount: Int
    let passedTests: Int
    let failedTests: Int
    let skippedTests: Int
    let expectedFailures: Int
    var runtimeWarnings: [Warning]?

    func check() throws {
        guard result == "Passed", totalTestCount == 1, passedTests == 1,
            failedTests == 0, skippedTests == 0, expectedFailures == 0
        else {
            throw Discrepancy(
                "A complete passing XCUITest run is required. Skips and expected failures are inconclusive.")
        }
    }
}

/// Per workflow, the healthy trace plus each ordered prefix and its differences
/// reconstructs every paired observation. The pointer-only gap is reported separately.
struct Proof: Codable, Equatable {
    struct Baseline: Codable, Equatable {
        let workflow: Workflow
        let checks: [Check]
    }

    struct PointerOnlyFault: Codable, Equatable {
        let control: String
        let afterAccessibilityPress: String
        let afterMouseClick: String
        let openedRecordAfterProbe: String
        let hiddenMouseDownsAfterProbe: String
        let visibleMouseDownsAfterProbe: String
        let localHandlers: PickerHandlerProbe
    }

    struct WindowRoutingFault: Codable, Equatable {
        let localHandlers: UndoProbe
        let visibleClick: UndoProbe
    }

    struct NativeControls: Codable, Equatable {
        let hidden: [Check]
        let visible: [Check]
    }

    struct MenuRoutingFault: Codable, Equatable {
        let localEquivalent: MenuProbe
        let visibleShortcut: MenuProbe
    }

    struct Scenario: Codable, Equatable {
        let workflow: Workflow
        let fault: Fault
        let compared: Int
        let hiddenMouseDowns: String?
        let visibleMouseDowns: String?
        let hiddenPreviewRoute: String?
        let visiblePreviewRoute: String?
        let hiddenWindowMouseDowns: String?
        let visibleWindowMouseDowns: String?
        let hiddenPinMouseDowns: String?
        let visiblePinMouseDowns: String?
        let visibleFill: [String]?
        let hiddenDraftKeys: String?
        let visibleDraftKeys: String?
        let functionOnlyDraftKeys: String?
        let hiddenPrefilledField: [Check]?
        let visiblePrefilledField: [Check]?
        let hiddenLinkRoute: String?
        let visibleLinkRoute: String?
        let hiddenShortcutRoute: [Check]?
        let visibleShortcutRoute: [Check]?
        let hiddenRevisionRoute: [Check]?
        let visibleRevisionRoute: [Check]?
        let hiddenLabelRoute: [Check]?
        let visibleLabelRoute: [Check]?
        let hiddenHistoryRoute: [Check]?
        let visibleHistoryRoute: [Check]?
        let hiddenAlternates: [HistorySample]?
        let visibleAlternates: [HistorySample]?
        let differences: [Check]
    }

    let observationsPerDriver: Int
    let baselines: [Baseline]
    let pointerOnlyFault: PointerOnlyFault
    let windowRoutingFault: WindowRoutingFault
    let menuRoutingFault: MenuRoutingFault
    let nativeControls: NativeControls
    let scenarios: [Scenario]

    init(hidden: [Run], visible: [Run]) throws {
        try compare(hidden: hidden, visible: visible)
        let localProbe = hidden.first { $0.fault == .pickerHealthy }
        let visibleProbe = visible.first { $0.fault == .pickerHealthy }
        guard let local = localProbe?.boundarySelection, let external = visibleProbe?.boundarySelection,
            let outcome = localProbe?.boundaryOutcome, let hiddenCount = localProbe?.boundaryMouseDowns,
            let visibleCount = visibleProbe?.boundaryMouseDowns,
            let handlers = localProbe?.pickerHandlers
        else { throw Discrepancy("Missing the negative control.") }
        pointerOnlyFault = PointerOnlyFault(
            control: "Clear selection", afterAccessibilityPress: local, afterMouseClick: external,
            openedRecordAfterProbe: outcome,
            hiddenMouseDownsAfterProbe: hiddenCount, visibleMouseDownsAfterProbe: visibleCount,
            localHandlers: handlers)
        guard let hiddenUndo = hidden.first(where: { $0.fault == .archiveHealthy })?.undo,
            let visibleUndo = visible.first(where: { $0.fault == .archiveHealthy })?.undo
        else { throw Discrepancy("Missing the window routing control.") }
        windowRoutingFault = WindowRoutingFault(localHandlers: hiddenUndo, visibleClick: visibleUndo)
        guard let hiddenMenu = hidden.first(where: { $0.fault == .draftHealthy })?.menu,
            let visibleMenu = visible.first(where: { $0.fault == .draftHealthy })?.menu
        else { throw Discrepancy("Missing the shortcut routing control.") }
        menuRoutingFault = MenuRoutingFault(localEquivalent: hiddenMenu, visibleShortcut: visibleMenu)
        guard let localControls = hidden.first(where: { $0.fault == .scheduleHealthy })?.nativeControls,
            let externalControls = visible.first(where: { $0.fault == .scheduleHealthy })?.nativeControls
        else { throw Discrepancy("Missing the stepper or segment probe.") }
        nativeControls = NativeControls(hidden: localControls, visible: externalControls)
        observationsPerDriver = hidden.reduce(0) { $0 + $1.checks.count }
        baselines = hidden.compactMap { run in
            guard run.fault == run.fault.workflow.baseline else { return nil }
            return Baseline(workflow: run.fault.workflow, checks: run.checks)
        }
        scenarios = try zip(hidden, visible).map { run, external in
            let workflow = run.fault.workflow
            guard let baseline = hidden.first(where: { $0.fault == workflow.baseline }) else {
                throw Discrepancy("Missing the healthy scenario for \(workflow).")
            }
            let pairs = zip(baseline.checks, run.checks)
            guard run.checks.count <= baseline.checks.count,
                pairs.allSatisfy({ $0.key == $1.key })
            else {
                throw Discrepancy("Unexpected step order for \(run.fault.rawValue).")
            }
            let differences = pairs.compactMap { $0 == $1 ? nil : $1 }
            guard run.fault == workflow.baseline || !differences.isEmpty else {
                throw Discrepancy("The injected fault \(run.fault.rawValue) was undetected.")
            }
            return Scenario(
                workflow: workflow, fault: run.fault, compared: run.checks.count,
                hiddenMouseDowns: run.mouseDowns, visibleMouseDowns: external.mouseDowns,
                hiddenPreviewRoute: run.previewRoute, visiblePreviewRoute: external.previewRoute,
                hiddenWindowMouseDowns: run.windowMouseDowns,
                visibleWindowMouseDowns: external.windowMouseDowns,
                hiddenPinMouseDowns: run.pinMouseDowns, visiblePinMouseDowns: external.pinMouseDowns,
                visibleFill: external.visibleFill,
                hiddenDraftKeys: run.draftKeys, visibleDraftKeys: external.draftKeys,
                functionOnlyDraftKeys: run.functionOnlyDraftKeys,
                hiddenPrefilledField: run.prefilledField, visiblePrefilledField: external.prefilledField,
                hiddenLinkRoute: run.linkRoute, visibleLinkRoute: external.linkRoute,
                hiddenShortcutRoute: run.shortcutRoute, visibleShortcutRoute: external.shortcutRoute,
                hiddenRevisionRoute: run.revisionRoute, visibleRevisionRoute: external.revisionRoute,
                hiddenLabelRoute: run.labelRoute, visibleLabelRoute: external.labelRoute,
                hiddenHistoryRoute: run.historyRoute, visibleHistoryRoute: external.historyRoute,
                hiddenAlternates: run.alternateHistories, visibleAlternates: external.alternateHistories,
                differences: differences
            )
        }
    }
}

struct UIManifest: Decodable {
    struct Attachment: Decodable {
        let exportedFileName: String
        let suggestedHumanReadableName: String
        let isAssociatedWithFailure: Bool
    }

    let testIdentifier: String
    let attachments: [Attachment]

    enum Test: String {
        case comparison = "VisibleDriver/testVisibleObservations()"
        case desktopProbe = "VisibleDriver/testDesktopInput()"
    }

    static func file(from entries: [Self], for test: Test = .comparison) throws -> String {
        guard entries.count == 1, let entry = entries.first,
            entry.testIdentifier == test.rawValue,
            entry.attachments.count == 1, let item = entry.attachments.first,
            item.suggestedHumanReadableName.hasPrefix("visible-observations"),
            item.exportedFileName.hasSuffix(".json"),
            !item.exportedFileName.contains("/"), !item.isAssociatedWithFailure
        else {
            throw Discrepancy("Expected one observation attachment from the visible driver.")
        }
        return item.exportedFileName
    }
}
