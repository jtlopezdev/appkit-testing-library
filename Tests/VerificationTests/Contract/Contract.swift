// This specification is never compiled into the visible application or its driver.
// Controls that cannot safely be activated have an explicit stopping point.
func expected(_ fault: Fault) -> Run {
    switch fault.workflow {
    case .picker: return expectedPicker(fault)
    case .settings: return expectedSettings(fault)
    case .archive: return expectedArchive(fault)
    case .draft: return expectedDraft(fault)
    case .transfer: return expectedTransfer(fault)
    case .schedule: return expectedSchedule(fault)
    case .order: return expectedOrder(fault)
    case .shortcuts: return expectedShortcuts(fault)
    case .directory: return expectedDirectory(fault)
    case .gallery: return expectedGallery(fault)
    case .revision: return expectedRevision(fault)
    case .label: return expectedLabel(fault)
    case .estimate: return expectedEstimate(fault)
    case .inventory: return expectedInventory(fault)
    case .history: return expectedHistory(fault)
    case .roster: return expectedRoster(fault)
    case .form: break
    }
    var run = Run(fault: fault)
    run.record("ready", "Ready")
    run.record("task.count", "1")
    run.record("notes.count", "1")
    run.record("pin.count", "1")
    run.record("task.initial", "")
    run.record("notes.initial", "")
    run.record("submit.label", expectedSubmitLabel(fault))
    run.record("submit.checkboxCount", fault == .wrongRole ? "1" : "0")
    switch fault {
    case .renamed, .wrongRole, .hidden:
        run.record("submit.count", "0")
        return run
    case .duplicate:
        run.record("submit.count", "2")
        return run
    default:
        run.record("submit.count", "1")
    }
    run.record("submit.enabled", fault == .disabled ? "false" : "true")
    if fault == .disabled { return run }
    run.record("pin.before", "0")
    let pinned = fault != .missedCenter && fault != .resetToggle
    run.record("pin.after", pinned ? "1" : "0")
    run.record("pin.action", fault == .missedCenter ? "Ready" : "Toggled")
    run.record("task.typed", "bookk")
    run.record("edits.typed", "Edited 5")
    run.record("task.edited", "book")
    run.record("notes.untouched", "")
    run.record("edits", fault == .staleEditFeedback ? "Edited 5" : "Edited 6")
    let result =
        switch fault {
        case .ignoredSubmit: "Edited 6"
        case .doubleSubmit: "Added 2 book pinned"
        case .resetToggle, .missedCenter: "Added 1 book plain"
        default: "Added 1 book pinned"
        }
    run.record("feedback", result)
    run.record("task.afterFocus", fault == .wrongFocus ? "zz" : "book")
    run.record("notes.afterFocus", fault == .wrongFocus ? "" : "zz")
    run.record("task.backTab", fault == .wrongFocus ? "zz" : "x")
    run.record("notes.backTab", fault == .wrongFocus ? "" : "zz")
    run.record("task.tab", fault == .wrongFocus ? "zz" : "x")
    run.record("notes.tab", fault == .wrongFocus ? "" : "y")
    // Shift-Tab from Task wraps to Details. Its multiline field accepts a
    // literal tab, so the unintended text must survive the next interaction.
    let prefix = fault == .wrongFocus ? "x\ty" : ""
    run.record("details.count", "1")
    run.record("details.initial", prefix)
    run.record("details.return", prefix + "one\n")
    run.record("details.complete", prefix + "one\ntwo")
    return run
}

private func expectedSubmitLabel(_ fault: Fault) -> String? {
    switch fault {
    case .renamed: "Post"
    case .wrongRole, .hidden: nil
    default: "Add task"
    }
}

enum Lane: String {
    case hidden, visible
}

func validate(_ runs: [Run], lane: Lane, stepper: StepperContract = .original) throws {
    guard runs.map(\.fault) == Fault.allCases else {
        let found = runs.map(\.fault.rawValue).joined(separator: ", ")
        throw Discrepancy("\(lane) has incomplete, repeated or reordered scenarios. Found [\(found)].")
    }
    try validateObservations(runs, lane: lane, stepper: stepper)
}

/// A runner check must prove that input arrived. It can never replace the full run.
func validateDesktopProbe(_ runs: [Run]) throws {
    guard runs.map(\.fault) == [.healthy] else {
        throw Discrepancy("Expected exactly one healthy task form in the desktop probe.")
    }
    try validateObservations(runs, lane: .visible, stepper: .original)
}

private func validateObservations(_ runs: [Run], lane: Lane, stepper: StepperContract) throws {
    for actual in runs {
        let reference = expected(actual.fault).checks
        let context = "\(lane) / \(actual.fault.rawValue)"
        try validateHistory(actual, lane: lane, context: context)
        guard actual.historyRoute == expectedHistoryRoute(actual.fault, lane) else {
            throw Discrepancy("\(context) unexpected history route \(actual.historyRoute.debugDescription).")
        }
        guard actual.labelRoute == expectedLabelRoute(actual.fault, lane) else {
            throw Discrepancy("\(context) unexpected label route \(actual.labelRoute.debugDescription).")
        }
        guard actual.revisionRoute == expectedRevisionRoute(actual.fault, lane) else {
            throw Discrepancy(
                "\(context) unexpected revision route \(actual.revisionRoute.debugDescription).")
        }
        guard actual.shortcutRoute == expectedShortcutRoute(actual.fault, lane) else {
            throw Discrepancy(
                "\(context) unexpected title input \(actual.shortcutRoute.debugDescription).")
        }
        let linkRoute: String? =
            actual.fault == .shortcutsHealthy
            ? (lane == .hidden ? "1 link, 0 intercepted" : "0 link, 1 intercepted") : nil
        guard actual.linkRoute == linkRoute else {
            throw Discrepancy("\(context) unexpected Command-K route \(actual.linkRoute.debugDescription).")
        }
        let prefilled = actual.fault == .orderHealthy ? expectedPrefilledField(lane) : nil
        guard actual.prefilledField == prefilled else {
            throw Discrepancy(
                "\(context) unexpected prefilled field edits \(actual.prefilledField.debugDescription).")
        }
        let nativeControls =
            actual.fault == .scheduleHealthy ? expectedNativeControls(lane, stepper: stepper) : nil
        guard actual.nativeControls == nativeControls else {
            throw Discrepancy(
                "\(context) unexpected stepper or segment effects \(actual.nativeControls.debugDescription).")
        }
        if actual.fault == .pickerHealthy && lane == .hidden {
            guard let probe = actual.pickerHandlers, probe.checks == reference,
                probe.openMouseDowns == "1", probe.clearMouseDowns == "1",
                probe.selection == "0", probe.opened == "Opened 2 Personal"
            else {
                throw Discrepancy(
                    "\(context) failed to reproduce the broken Clear handler on a fresh picker.")
            }
        } else if actual.pickerHandlers != nil {
            throw Discrepancy("\(context) has an unexpected local mouse probe.")
        }
        // A blocked click and a genuine center miss both leave Pin off.
        // Only the latter reaches the checkbox. Early lookup failures never try it.
        let pinDowns: String? =
            actual.fault.workflow == .form && reference.contains { $0.key == "pin.before" }
            ? (lane == .visible ? "1" : "0") : nil
        guard actual.pinMouseDowns == pinDowns else {
            throw Discrepancy(
                "\(context) expected \(pinDowns.debugDescription) Pin mouse-downs, got \(actual.pinMouseDowns.debugDescription)."
            )
        }
        let windowDowns: String? =
            switch actual.fault.workflow {
            case .archive: lane == .hidden ? "0" : "3"
            case .gallery: lane == .hidden ? "0" : "8"
            case .label: lane == .hidden ? "0" : "6"
            case .roster: lane == .hidden ? "0" : "4"
            default: nil
            }
        guard actual.windowMouseDowns == windowDowns else {
            throw Discrepancy("\(context) has an unexpected window mouse-down count.")
        }
        var fill: [String]?
        if actual.fault.workflow == .archive && lane == .visible {
            fill =
                actual.fault == .stuckHighlight
                ? ["light", "blue", "blue", "blue"] : ["light", "light", "light", "light"]
        }
        guard actual.visibleFill == fill else {
            throw Discrepancy("\(context) unexpected button colors \(actual.visibleFill.debugDescription).")
        }
        var undo: UndoProbe?
        if actual.fault == .archiveHealthy {
            undo =
                lane == .hidden
                ? UndoProbe(route: "1 undo, 0 intercepted", result: "Restored Invoice")
                : UndoProbe(route: "0 undo, 1 intercepted", result: "Archived 2 Invoice")
        }
        guard actual.undo == undo else {
            throw Discrepancy("\(context) unexpected Undo routing \(actual.undo.debugDescription).")
        }
        for (wanted, found) in zip(reference, actual.checks) where wanted != found {
            throw Discrepancy(
                "\(context) expected \(wanted.key)=\(wanted.value.debugDescription), got \(found.key)=\(found.value.debugDescription)."
            )
        }
        let previewRoute: String? =
            actual.fault.workflow == .settings
            ? (lane == .hidden ? "Press 1, double 0" : "Press 0, double 1") : nil
        guard actual.previewRoute == previewRoute else {
            throw Discrepancy(
                "\(context) expected \(previewRoute.debugDescription), observed \(actual.previewRoute.debugDescription)."
            )
        }
        let pressed = reference.contains {
            [
                "feedback", "press.outcome", "draft.saved", "queue.outcome", "schedule.receipt",
                "confirm.result", "click.effect", "contact.open", "revision.receipt",
                "label.receipt", "estimate.receipt", "ship.receipt", "history.receipt", "roster.receipt",
            ].contains($0.key)
        }
        let arrows = lane == .hidden ? draftKeySequence : functionOnlyDraftKeySequence
        let keySequence = actual.fault.workflow == .draft ? arrows : nil
        guard actual.draftKeys == keySequence else {
            throw Discrepancy(
                "\(context) expected key events \(keySequence.debugDescription), got \(actual.draftKeys.debugDescription)."
            )
        }
        let alternate =
            lane == .hidden && actual.fault.workflow == .draft ? functionOnlyDraftKeySequence : nil
        guard actual.functionOnlyDraftKeys == alternate else {
            throw Discrepancy("\(context) has an unexpected or missing function-only arrow measurement.")
        }
        var menu: MenuProbe?
        if actual.fault == .draftHealthy {
            menu =
                lane == .hidden
                ? MenuProbe(answer: false, effect: "1 responder, 0 menu")
                : MenuProbe(answer: nil, effect: "1 responder, 1 menu")
        }
        guard actual.menu == menu else {
            throw Discrepancy("\(context) unexpected shortcut route \(actual.menu.debugDescription).")
        }
        let boundary: String? = actual.fault == .pickerHealthy ? (lane == .hidden ? "none" : "0") : nil
        let total: String? = actual.fault == .pickerHealthy ? (lane == .hidden ? "0" : "1") : nil
        let afterProbe: String? = actual.fault == .pickerHealthy ? "Opened 2 Personal" : nil
        guard actual.boundaryOutcome == afterProbe else {
            throw Discrepancy("\(context) changed the opened record during the negative control.")
        }
        guard actual.boundaryMouseDowns == total else {
            throw Discrepancy(
                "\(context) did not observe the expected mouse route through the negative control.")
        }
        guard actual.boundarySelection == boundary else {
            throw Discrepancy(
                "\(context) unexpected selection in the pointer-only fault probe. Expected \(boundary.debugDescription), observed \(actual.boundarySelection.debugDescription)."
            )
        }
        let expectedMouseDowns: String? = pressed ? (lane == .visible ? "1" : "0") : nil
        guard actual.mouseDowns == expectedMouseDowns else {
            throw Discrepancy(
                "\(context) failed the mouse-down check. Verify the two exports are independent.")
        }
        guard actual.checks.count == reference.count else {
            throw Discrepancy(
                "\(context) expected \(reference.count) observations, got \(actual.checks.count).")
        }
    }
}

func compare(hidden: [Run], visible: [Run], stepper: StepperContract = .original) throws {
    try validate(hidden, lane: .hidden)
    try validate(visible, lane: .visible, stepper: stepper)
    guard hidden.map(\.checks) == visible.map(\.checks) else {
        throw Discrepancy("The two observation sequences differ.")
    }
}
