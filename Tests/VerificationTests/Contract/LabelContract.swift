// Positions count UTF-16 units. Keep the decomposed accents intact even
// though Swift would consider their precomposed equivalents equal.
func expectedLabel(_ fault: Fault) -> Run {
    var run = Run(fault: fault)
    let sender = fault == .prependSender ? "xseed" : "seedx"
    let route = fault == .appendRoute ? "A🌙🌙Ax" : "A🌙x🌙A"
    let unit = fault == .appendUnit ? "7B2" : "27B"
    let code = "e\u{301}-e\u{301}"
    let fields = [
        ("sender", "seed", fault == .prependSender ? 0 : 4, sender),
        ("route", "A🌙🌙A", fault == .appendRoute ? 6 : 3, route),
        ("unit", "7B", fault == .appendUnit ? 2 : 0, unit),
        ("code", "e\u{301}e\u{301}", 2, code),
    ]
    for (index, field) in fields.enumerated() {
        let (name, start, caret, result) = field
        run.record(name + ".count", "1")
        run.record(name + ".initial", start)
        run.record(name + ".caret", "\(caret)+0")
        run.record(name + ".edited", result)
        run.record(name + ".after", "\(caret + 1)+0")
        run.record(name + ".changes", "\(index + 1)")
    }
    run.record("unit.preview", fault == .staleUnitPreview ? "Unit 7B" : "Unit \(unit)")
    let veto = fault == .vetoedLabelMark
    let partial = fault == .shortLabelSelection
    let note = partial ? "ok\nab🌙!🌙cd\nend" : "ok"
    run.record("note.count", "1")
    run.record("note.initial", "one\nab🌙🌙cd\nend")
    run.record("note.caret", "8+0")
    run.record("note.edited", veto ? "one\nab🌙🌙cd\nend" : "one\nab🌙!🌙cd\nend")
    run.record("note.after", veto ? "8+0" : "9+0")
    run.record("note.changes", veto ? "0" : "1")
    run.record("note.selection", partial ? "0+3" : (veto ? "0+16" : "0+17"))
    run.record("note.commands", "1")
    run.record("note.replaced", note)
    run.record("note.end", "2+0")
    run.record("note.total", veto ? "2" : "3")
    run.record("label.before", "No label")
    let number = fault == .duplicateLabel ? 2 : 1
    let printedUnit = fault == .oldLabelUnit ? "7B" : unit
    let printedCode = fault == .normalizedLabelCode ? "é-é" : code
    let comment = partial ? "ok/ab🌙!🌙cd/end" : "ok"
    run.record(
        "label.receipt", "Label \(number) \(sender) | \(route) | \(printedUnit) | \(printedCode) | \(comment)"
    )
    return run
}

func expectedLabelRoute(_ fault: Fault, _ lane: Lane) -> [Check]? {
    guard fault.workflow == .label else { return nil }
    let result = fault == .shortLabelSelection ? "rejected" : "selected"
    var route = [Check("delivery", lane == .hidden ? result : "Command-A")]
    guard fault == .labelHealthy else { return route }
    let local = lane == .hidden
    route.append(Check("sender.overrides", local ? "0" : "1"))
    route.append(Check("sender.position", local ? "5+0" : "0+5"))
    route.append(Check("sender.insert", local ? "seedxq" : "q"))
    route.append(Check("sender.intercepts", local ? "0" : "1"))
    route.append(Check("sender.selection", local ? "0+6" : "1+0"))
    route.append(Check("sender.result", local ? "n" : "qn"))
    return route
}
