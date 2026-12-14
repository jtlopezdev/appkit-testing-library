// This specification is never compiled into the visible application or its driver.
// Controls that cannot safely be activated have an explicit stopping point.
func expected(_ fault: Fault) -> Run {
    var run = Run(fault: fault)
    run.record("ready", "Ready")
    run.record("task.count", "1")
    run.record("notes.count", "1")
    run.record("pin.count", "1")
    run.record("task.initial", "")
    run.record("notes.initial", "")
    run.record("submit.label", switchLabel(fault))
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
    run.record("pin.after", fault == .resetToggle ? "0" : "1")
    run.record("task.typed", "bookk")
    run.record("task.edited", "book")
    run.record("notes.untouched", "")
    run.record("edits", fault == .lostEdit ? "Edited 5" : "Edited 6")
    let result = switch fault {
    case .ignoredSubmit: "Edited 6"
    case .doubleSubmit: "Added 2 book pinned"
    case .resetToggle: "Added 1 book plain"
    default: "Added 1 book pinned"
    }
    run.record("feedback", result)
    run.record("task.afterFocus", fault == .wrongFocus ? "zz" : "book")
    run.record("notes.afterFocus", fault == .wrongFocus ? "" : "zz")
    return run
}

private func switchLabel(_ fault: Fault) -> String? {
    switch fault {
    case .renamed: "Post"
    case .wrongRole, .hidden: nil
    default: "Add task"
    }
}

struct Discrepancy: Error, CustomStringConvertible {
    let description: String

    init(_ description: String) { self.description = description }
}

func validate(_ runs: [Run], lane: String) throws {
    guard runs.map(\.fault) == Fault.allCases else {
        let found = runs.map(\.fault.rawValue).joined(separator: ", ")
        throw Discrepancy("\(lane) has incomplete, repeated or reordered scenarios. Found [\(found)].")
    }
    for actual in runs {
        let reference = expected(actual.fault).checks
        let context = "\(lane) / \(actual.fault.rawValue)"
        for (wanted, found) in zip(reference, actual.checks) where wanted != found {
            throw Discrepancy("\(context) expected \(wanted.key)=\(wanted.value.debugDescription), got \(found.key)=\(found.value.debugDescription).")
        }
        guard actual.checks.count == reference.count else {
            throw Discrepancy("\(context) expected \(reference.count) observations, got \(actual.checks.count).")
        }
    }
}

func compare(hidden: [Run], visible: [Run]) throws {
    try validate(hidden, lane: "Hidden AppKit")
    try validate(visible, lane: "Visible XCUITest")
    guard hidden == visible else { throw Discrepancy("The two observation sequences differ.") }
}
