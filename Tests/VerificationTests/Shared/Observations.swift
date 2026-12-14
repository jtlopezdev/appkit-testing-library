// The two drivers share data types and the fixture, never lookup or action code.
enum Fault: String, CaseIterable, Codable, Sendable {
    case healthy
    case renamed, wrongRole, hidden, duplicate, disabled
    case missedCenter, resetToggle, staleEditFeedback, ignoredSubmit, doubleSubmit, wrongFocus

    case pickerHealthy, ignoredNavigation, lostIdentity, staleEmptyState
    case openedWhileEmpty, wrongDestination, doubleActivation, brokenReplacement

    case settingsHealthy, revertedSwitch, staleLevel, duplicatePreview, lateWarning
    case staleDigestValue, missingDigestWrite

    case archiveHealthy, archivedOnDown, archivedOutside, ignoredRelease, duplicateArchive
    case wrongArchive, stuckHighlight, lostArchiveLabel

    case draftHealthy, shortSelection, vetoedReplacement, ignoredForwardDelete, lostWordSelection
    case savedOldDraft, ignoredReview, reviewedOldDraft, doubleReview

    case transferHealthy, unlockedRow, singleSelection, staleBatchCount, wrongDocumentLabel
    case blockedExpansion, wrongFolder, queuedFirstOnly, doubleQueue

    case scheduleHealthy, weeklyReverted, lostMixed, staleCadence, wrongCadence, doubleApply

    case orderHealthy, acceptedZero, silentRejection, staleValidation, missedCommit
    case reviewedOldReference, wrongQuantity, doubleOrder

    case shortcutsHealthy, missingReviewKey, missingSaveKey, missingCopyKey, staleShortcutTitle
    case duplicateShortcutCopy, ignoredDismissal

    case directoryHealthy, lateContactList, staleContactID, resetContactSelection
    case previewFirstContact, duplicateContactOpen, staleContactStatus

    case galleryHealthy, missingRange, ignoredCommandToggle, optionChangesSelection
    case ignoredFrameOpen, wrongFrame, duplicateFrameOpen, ignoredAlternateOpen

    case revisionHealthy, missedLineStart, partialRevision, vetoedInitial, staleMatchCount
    case publishedOldHeading, publishedOldBody

    case labelHealthy, prependSender, appendRoute, appendUnit, vetoedLabelMark, shortLabelSelection
    case staleUnitPreview, oldLabelUnit, normalizedLabelCode, duplicateLabel

    case estimateHealthy, lateBase, earlyFee, missingGrouping, staleTotal, wrongBase, wrongFee
    case duplicateEstimate

    case inventoryHealthy, lostInventoryEnd, lostInventoryHome, wrongTypeMatch, lostInventoryRange
    case stalePartBadge, firstPartOnly, staleStock, duplicateShipment

    case historyHealthy, skippedUndo, skippedRedo, forgottenHistory
    case lostSecondUndo, savedOlderCaption, duplicateCaption

    case rosterHealthy, missedShiftPreview, replacedShift, acceptedLockedShift
    case wrongShiftMember, staleShiftDisplay, savedOldRoster, duplicateRoster

    var workflow: Workflow {
        switch self {
        case .healthy, .renamed, .wrongRole, .hidden, .duplicate, .disabled, .missedCenter, .resetToggle,
            .staleEditFeedback, .ignoredSubmit, .doubleSubmit, .wrongFocus:
            .form
        case .pickerHealthy, .ignoredNavigation, .lostIdentity, .staleEmptyState, .openedWhileEmpty,
            .wrongDestination, .doubleActivation, .brokenReplacement:
            .picker
        case .settingsHealthy, .revertedSwitch, .staleLevel, .duplicatePreview, .lateWarning,
            .staleDigestValue, .missingDigestWrite:
            .settings
        case .archiveHealthy, .archivedOnDown, .archivedOutside, .ignoredRelease, .duplicateArchive,
            .wrongArchive, .stuckHighlight, .lostArchiveLabel:
            .archive
        case .draftHealthy, .shortSelection, .vetoedReplacement, .ignoredForwardDelete, .lostWordSelection,
            .savedOldDraft, .ignoredReview, .reviewedOldDraft, .doubleReview:
            .draft
        case .transferHealthy, .unlockedRow, .singleSelection, .staleBatchCount, .wrongDocumentLabel,
            .blockedExpansion, .wrongFolder, .queuedFirstOnly, .doubleQueue:
            .transfer
        case .scheduleHealthy, .weeklyReverted, .lostMixed, .staleCadence, .wrongCadence, .doubleApply:
            .schedule
        case .orderHealthy, .acceptedZero, .silentRejection, .staleValidation, .missedCommit,
            .reviewedOldReference, .wrongQuantity, .doubleOrder:
            .order
        case .shortcutsHealthy, .missingReviewKey, .missingSaveKey, .missingCopyKey, .staleShortcutTitle,
            .duplicateShortcutCopy, .ignoredDismissal:
            .shortcuts
        case .directoryHealthy, .lateContactList, .staleContactID, .resetContactSelection,
            .previewFirstContact, .duplicateContactOpen, .staleContactStatus:
            .directory
        case .galleryHealthy, .missingRange, .ignoredCommandToggle, .optionChangesSelection,
            .ignoredFrameOpen, .wrongFrame, .duplicateFrameOpen, .ignoredAlternateOpen:
            .gallery
        case .revisionHealthy, .missedLineStart, .partialRevision, .vetoedInitial, .staleMatchCount,
            .publishedOldHeading, .publishedOldBody:
            .revision
        case .labelHealthy, .prependSender, .appendRoute, .appendUnit, .vetoedLabelMark,
            .shortLabelSelection, .staleUnitPreview, .oldLabelUnit, .normalizedLabelCode, .duplicateLabel:
            .label
        case .estimateHealthy, .lateBase, .earlyFee, .missingGrouping, .staleTotal, .wrongBase,
            .wrongFee, .duplicateEstimate:
            .estimate
        case .inventoryHealthy, .lostInventoryEnd, .lostInventoryHome, .wrongTypeMatch, .lostInventoryRange,
            .stalePartBadge, .firstPartOnly, .staleStock, .duplicateShipment:
            .inventory
        case .historyHealthy, .skippedUndo, .skippedRedo, .forgottenHistory,
            .lostSecondUndo, .savedOlderCaption, .duplicateCaption:
            .history
        case .rosterHealthy, .missedShiftPreview, .replacedShift, .acceptedLockedShift,
            .wrongShiftMember, .staleShiftDisplay, .savedOldRoster, .duplicateRoster:
            .roster
        }
    }
}

enum Workflow: String, CaseIterable, Codable, Sendable {
    case form, picker, settings, archive, draft, transfer, schedule, order, shortcuts, directory, gallery
    case revision, label, estimate, inventory, history, roster

    var baseline: Fault {
        switch self {
        case .form: .healthy
        case .picker: .pickerHealthy
        case .settings: .settingsHealthy
        case .archive: .archiveHealthy
        case .draft: .draftHealthy
        case .transfer: .transferHealthy
        case .schedule: .scheduleHealthy
        case .order: .orderHealthy
        case .shortcuts: .shortcutsHealthy
        case .directory: .directoryHealthy
        case .gallery: .galleryHealthy
        case .revision: .revisionHealthy
        case .label: .labelHealthy
        case .estimate: .estimateHealthy
        case .inventory: .inventoryHealthy
        case .history: .historyHealthy
        case .roster: .rosterHealthy
        }
    }
}

struct Check: Equatable, Codable, Sendable {
    let key: String
    let value: String?

    static func == (lhs: Self, rhs: Self) -> Bool {
        guard lhs.key.utf8.elementsEqual(rhs.key.utf8) else { return false }
        switch (lhs.value, rhs.value) {
        case (.none, .none): return true
        case (.some(let a), .some(let b)): return a.utf8.elementsEqual(b.utf8)
        default: return false
        }
    }

    init(_ key: String, _ value: String?) {
        self.key = key
        self.value = value
    }
}

/// A second fresh picker driven through direct mouse handlers, including
/// the same broken Clear button. Kept out of the paired observation count.
struct PickerHandlerProbe: Equatable, Codable, Sendable {
    let checks: [Check]
    let openMouseDowns: String?
    let clearMouseDowns: String?
    let selection: String?
    let opened: String?
}

struct UndoProbe: Equatable, Codable, Sendable {
    let route: String?
    let result: String?
}

/// A shortcut handled by the view but incorrectly declined. Only the quiet
/// driver gets the responder's actual return value. Both can read the effect.
struct MenuProbe: Equatable, Codable, Sendable {
    let answer: Bool?
    let effect: String?
}

// Each alternate editor has its own app launch or fresh hidden window.
enum HistoryMode: String, Codable, Sendable {
    case textKit1, textKit2, omitRefresh1, omitRefresh2
}

struct HistorySample: Equatable, Codable, Sendable {
    let mode: HistoryMode
    let checks: [Check]
    let route: [Check]?
    let mouseDowns: String?

    init(_ mode: HistoryMode, _ run: Run) {
        self.mode = mode
        checks = run.checks
        route = run.historyRoute
        mouseDowns = run.mouseDowns
    }
}

struct Run: Equatable, Codable, Sendable {
    let fault: Fault
    var checks: [Check] = []
    var mouseDowns: String?
    /// Independent counters for the accessibility action and the gesture recognizer.
    var previewRoute: String?
    /// Deliberate pointer-only regression observed after all paired checks.
    var boundarySelection: String?
    var boundaryMouseDowns: String?
    var boundaryOutcome: String?
    var pickerHandlers: PickerHandlerProbe?
    var windowMouseDowns: String?
    var pinMouseDowns: String?
    /// External pixel observations, in initial, outside, click, inside order.
    var visibleFill: [String]?
    var undo: UndoProbe?
    var draftKeys: String?
    var functionOnlyDraftKeys: String?
    var menu: MenuProbe?
    /// Quiet refusal vs. visible activation. Kept outside the paired checks.
    var nativeControls: [Check]?
    /// Typing after first-responder focus vs. a center click on a nonempty field.
    var prefilledField: [Check]?
    /// A parent handles Command-K before the visible button can receive it.
    var linkRoute: String?
    /// Field commits and the editor seen during the Review and Dismiss actions.
    var shortcutRoute: [Check]?
    /// Command-arrow shortcut offers and the visible-only popup probes.
    var revisionRoute: [Check]?
    /// Select All delivery and a deliberate mouse and shortcut override after creation.
    var labelRoute: [Check]?
    /// Menu vs. button delivery, followed by two independent version preview gestures.
    var historyRoute: [Check]?
    var alternateHistories: [HistorySample]?

    mutating func record(_ key: String, _ value: String?) {
        checks.append(Check(key, value))
    }
}
