// Results for "al" arrive first. The older page for "a" has the same size.
// Even unchanged labels and selection do not prove which contact opens.
func expectedDirectory(_ fault: Fault) -> Run {
    var run = Run(fault: fault)
    run.record("directory.ready", "No contact opened")
    run.record("search.count", "1")
    run.record("contacts.count", "1")
    run.record("preview.count", "1")
    run.record("open.count", "1")
    run.record("pending.query", "a")
    run.record("pending.rows", "0")
    run.record("pending.names", "")
    run.record("pending.selection", "none")
    run.record("pending.status", "Searching a")
    run.record("pending.requests", "1 a")
    run.record("pending.delivery", "Waiting")
    let names = "Alex | Home, Alex | Work"
    run.record("latest.query", "al")
    run.record("latest.rows", "2")
    run.record("latest.names", names)
    run.record("latest.selection", "0")
    run.record("latest.status", "2 for al")
    run.record("latest.requests", "1 a, 2 al")
    run.record("latest.delivery", "2 al")
    run.record("chosen.query", "al")
    run.record("chosen.rows", "2")
    run.record("chosen.names", names)
    run.record("chosen.selection", "1")
    run.record("chosen.status", "2 for al")
    run.record("chosen.preview", "No preview")
    let lost = fault == .resetContactSelection
    let outdated = fault == .lateContactList
    run.record("late.query", "al")
    run.record("late.rows", "2")
    run.record("late.names", outdated ? "Aaron | Home, Amy | Work" : names)
    run.record("late.selection", lost ? "none" : "1")
    run.record("late.status", outdated || fault == .staleContactStatus ? "2 for a" : "2 for al")
    run.record("late.requests", "1 a, 2 al")
    run.record("late.delivery", "2 al, 1 a")
    run.record("late.preview", fault == .previewFirstContact ? "Preview P4" : "Preview T7")
    run.record("late.outcome", "No contact opened")
    let identity = outdated || fault == .staleContactID ? "Z9" : "T7"
    let opens = fault == .duplicateContactOpen ? 2 : 1
    run.record("contact.open", lost ? "No selection" : "Opened \(opens) \(identity)")
    run.record("open.selection", lost ? "none" : "1")
    return run
}
