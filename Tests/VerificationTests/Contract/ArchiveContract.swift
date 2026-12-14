// Literal checkpoints independent of the buttons, window and both drivers.
func expectedArchive(_ fault: Fault) -> Run {
    var run = Run(fault: fault)
    run.record("archive.ready", "Invoice")
    run.record("archive.count", "1")
    run.record("undo.count", "1")
    run.record("names.initial", "")
    run.record("initial.status", "Inbox")
    run.record("initial.phase", "No action")
    run.record("initial.state", "Idle")
    run.record("initial.route", "0 down, 0 up, 0 drags, 0 AX")
    run.record("initial.undo", "0 undo, 0 intercepted")
    let premature = fault == .archivedOnDown || fault == .archivedOutside
    let phase = fault == .archivedOnDown ? "On down" : "On up"
    let state = fault == .stuckHighlight ? "Armed" : "Idle"
    run.record("outside.status", premature ? "Archived 1 Invoice" : "Inbox")
    run.record("outside.phase", premature ? phase : "No action")
    run.record("outside.state", state)
    run.record("outside.route", "1 down, 1 up, 1 drag, 0 AX")
    run.record("outside.undo", "0 undo, 0 intercepted")
    let results: (String, String)
    switch fault {
    case .archivedOnDown, .archivedOutside: results = ("Archived 2 Invoice", "Archived 3 Invoice")
    case .ignoredRelease: results = ("Inbox", "Inbox")
    case .duplicateArchive: results = ("Archived 2 Invoice", "Archived 4 Invoice")
    case .wrongArchive: results = ("Archived 1 Receipt", "Archived 2 Receipt")
    default: results = ("Archived 1 Invoice", "Archived 2 Invoice")
    }
    run.record("click.status", results.0)
    run.record("click.phase", fault == .ignoredRelease ? "No action" : phase)
    run.record("click.state", state)
    run.record("click.route", "2 down, 2 up, 1 drag, 0 AX")
    run.record("click.undo", "0 undo, 0 intercepted")
    run.record("inside.status", results.1)
    run.record("inside.phase", fault == .ignoredRelease ? "No action" : phase)
    run.record("inside.state", state)
    run.record("inside.route", "3 down, 3 up, 2 drags, 0 AX")
    run.record("inside.undo", "0 undo, 0 intercepted")
    run.record("archive.finalCount", fault == .lostArchiveLabel ? "0" : "1")
    run.record("archive.identifierCount", "1")
    run.record("names.after", fault == .lostArchiveLabel ? "archiveAction" : "")
    return run
}
