// Each edit in this single-line correction is a separate user action.
// The visible and hidden TextKit 1 editors select the restored character.
func expectedHistory(
    _ fault: Fault, selectsRestoredLetter: Bool = true, stalePreview: Bool = false
) -> Run {
    var run = Run(fault: fault)
    run.record("caption.count", "1")
    run.record("caption.initial", "")
    run.record("history.before", "No save")
    func observe(
        _ step: String, _ text: String, _ selection: String, _ availability: String, preview: String? = nil
    ) {
        run.record(step + ".text", text)
        run.record(step + ".selection", selection)
        run.record(step + ".preview", "Caption " + (preview ?? text))
        run.record(step + ".history", availability)
    }
    observe("typed", "cat", "3+0", "Undo")
    observe("selected", "cat", "2+1", "Undo")
    observe("corrected", "car", "3+0", "Undo")
    let skip = fault == .skippedUndo
    let reset = fault == .forgottenHistory
    let afterUndo = skip ? "car" : "cat"
    let restored = selectsRestoredLetter ? "2+1" : "3+0"
    let available = skip ? "Undo" : (reset ? "Empty" : "Undo Redo")
    observe(
        "undo", afterUndo, skip ? "3+0" : restored, available,
        preview: stalePreview ? "car" : nil)
    let noRedo = fault == .skippedRedo || reset
    observe("redo", noRedo ? "cat" : "car", noRedo ? restored : "3+0", noRedo ? available : "Undo")
    let missing = fault == .skippedRedo
    let lost = fault == .lostSecondUndo
    let text = missing ? "" : (lost ? "car" : "cat")
    let history = missing ? "Redo" : (lost ? "Undo" : (reset ? "Empty" : "Undo Redo"))
    observe("again", text, missing ? "0+0" : (lost ? "3+0" : restored), history)
    let newValue = text + "!"
    observe("branch", newValue, missing ? "1+0" : "4+0", "Undo")
    observe("discarded", newValue, missing ? "1+0" : "4+0", "Undo")
    let saved = fault == .savedOlderCaption ? "cat" : newValue
    let count = fault == .duplicateCaption ? 2 : 1
    run.record("history.receipt", "Saved \(count) \(saved)")
    return run
}

// Two menu commands and two button clicks vs. four semantic button presses.
// The backup's double-click recognizer is deliberately disabled.
func expectedHistoryRoute(_ fault: Fault, _ lane: Lane, modern: Bool = false) -> [Check]? {
    guard fault.workflow == .history else { return nil }
    let local = lane == .hidden
    let commands =
        switch fault {
        case .skippedUndo, .forgottenHistory: 1
        case .skippedRedo, .lostSecondUndo: 2
        default: 3
        }
    // Five typed characters. A history action that changes the text adds one
    // callback, except with the unordered TextKit 2 editor.
    let edits = modern && local ? 5 : 5 + commands
    var route = [
        Check("undo", local ? "Button U" : "Menu U"),
        Check("redo", local ? "Button U Button R" : "Menu U Menu R"),
        Check("all", local ? "Button U Button R Button U Button R" : "Menu U Menu R Button U Button R"),
        Check("downs", local ? "0" : "4"),
        Check("editor", "TextKit \(modern ? 2 : 1), \(edits) edits"),
    ]
    guard fault == .historyHealthy else { return route }
    route.append(Check("before.repaint", "light light"))
    route.append(Check("saved.repaint", local ? "blue blue" : "blue light"))
    route.append(Check("initial", "No version"))
    route.append(Check("original", local ? "AX 1 Original" : "Double 1 Original"))
    route.append(Check("original.downs", local ? "0" : "6"))
    route.append(Check("backup", local ? "AX 2 Backup" : "Double 1 Original"))
    route.append(Check("backup.downs", local ? "0" : "8"))
    return route
}

// Keep every checkpoint of the initial TextKit 2 comparison. Losing a
// history refresh affects only this editor in the hidden window.
func expectedAlternates(_ fault: Fault, _ lane: Lane) -> [HistorySample]? {
    guard fault.workflow == .history else { return nil }
    func sample(_ mode: HistoryMode, modern: Bool, stale: Bool = false) -> HistorySample {
        let hiddenModern = modern && lane == .hidden
        var run = expectedHistory(fault, selectsRestoredLetter: !hiddenModern, stalePreview: stale)
        run.mouseDowns = lane == .hidden ? "0" : "1"
        run.historyRoute = expectedHistoryRoute(fault, lane, modern: modern)
        return HistorySample(mode, run)
    }
    var other = [sample(.textKit2, modern: true)]
    if fault == .historyHealthy {
        other.append(sample(.omitRefresh1, modern: false))
        other.append(sample(.omitRefresh2, modern: true, stale: lane == .hidden))
    }
    return other
}

func validateHistory(_ run: Run, lane: Lane, context: String) throws {
    let expected = expectedAlternates(run.fault, lane)
    guard run.alternateHistories == expected else {
        throw historyDiscrepancy(context, expected: expected, actual: run.alternateHistories)
    }
}

// An unexpected result in the alternate editors can be a platform change.
// Pinpoint it without dumping all the other launches into the test log.
private func historyDiscrepancy(
    _ context: String, expected: [HistorySample]?, actual: [HistorySample]?
) -> Discrepancy {
    guard let expected, let actual, expected.map(\.mode) == actual.map(\.mode) else {
        let wanted = expected?.map(\.mode.rawValue).joined(separator: ", ") ?? "none"
        let found = actual?.map(\.mode.rawValue).joined(separator: ", ") ?? "none"
        return Discrepancy("\(context) expected editor runs [\(wanted)], got [\(found)].")
    }
    for (wanted, found) in zip(expected, actual) where wanted != found {
        let editor = "\(context) / \(wanted.mode.rawValue)"
        for (kind, left, right) in [
            ("check", Optional(wanted.checks), Optional(found.checks)),
            ("route", wanted.route, found.route),
        ] where left != right {
            for (index, pair) in zip(left ?? [], right ?? []).enumerated() where pair.0 != pair.1 {
                let (a, b) = pair
                return Discrepancy(
                    "\(editor) \(kind) \(index + 1) expected \(a.key)=\(a.value.debugDescription), got \(b.key)=\(b.value.debugDescription)."
                )
            }
            return Discrepancy(
                "\(editor) \(kind) count expected \(left?.count.description ?? "none"), got \(right?.count.description ?? "none")."
            )
        }
        return Discrepancy(
            "\(editor) expected \(wanted.mouseDowns.debugDescription) mouse-downs, got \(found.mouseDowns.debugDescription)."
        )
    }
    return Discrepancy("\(context) unexpected alternate editor history.")
}

extension Proof {
    /// Count alternate launches separately. The TextKit 2 position and
    /// preview differences must survive both recording and reconstruction.
    func historySummary() throws -> String {
        var extras = 0
        var modern = 0
        var differences = 0
        for item in scenarios where item.workflow == .history {
            guard let local = item.hiddenAlternates, let external = item.visibleAlternates,
                local.map(\.mode) == external.map(\.mode)
            else { throw Discrepancy("Missing alternate editor records for \(item.fault).") }
            extras += local.count
            for (a, b) in zip(local, external) where a.mode == .textKit2 || a.mode == .omitRefresh2 {
                guard a.checks.count == b.checks.count else {
                    throw Discrepancy("Unequal editor trace lengths for \(item.fault).")
                }
                modern += a.checks.count
                differences += zip(a.checks, b.checks).filter { $0 != $1 }.count
            }
        }
        return """
            HISTORY  \(extras) additional editor runs per driver. TextKit 2 differed at \(differences) of \(modern) checkpoints.
            EXPECTED GAP  Undo in the hidden TextKit 2 editor left a caret and sent no text change. The focused foreground editor selected the restored letter and sent a change.
            EXPECTED GAP  Offscreen drawing updated both indicators. Only one refreshed on screen. Two actual clicks on Backup failed to open it despite a working accessibility press.
            """
    }
}
