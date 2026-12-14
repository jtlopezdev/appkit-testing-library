// Handwritten expectations for a second workflow. Compiled into neither
// the app nor its UI driver. Row labels alone cannot identify the two Atlases.
func expectedPicker(_ fault: Fault) -> Run {
    var run = Run(fault: fault)
    let narrowed = "Atlas | Personal, Atlas | Work"
    let edited = "Beta | Plans, " + narrowed + ", Delta | Inbox"
    let broken = fault == .brokenReplacement
    let stationary = fault == .ignoredNavigation
    let stale = fault == .staleEmptyState
    let accidental = fault == .openedWhileEmpty
    run.record("picker.ready", "Ready")
    run.record("search.count", "1")
    run.record("table.count", "1")
    run.record("actions.count", "1")
    run.record("open.globalCount", "2")
    run.record("open.count", "1")
    run.record("initial.filter", "")
    run.record("initial.rows", "5")
    run.record("initial.selection", "0")
    run.record("initial.text", edited + ", Tools | Drafts")
    run.record("initial.status", "5 spaces")
    run.record("empty.filter", "xx")
    run.record("empty.rows", "0")
    run.record("empty.selection", "none")
    run.record("empty.text", "")
    run.record("empty.status", stale ? "5 spaces" : "No results")
    run.record("empty.beforeReturn", "Ready")
    run.record("empty.return", accidental ? "Opened 1 Plans" : "Ready")
    run.record("edited.filter", broken ? "xxa" : "a")
    run.record("edited.rows", broken ? "0" : "4")
    run.record("edited.selection", broken ? "none" : "0")
    run.record("edited.text", broken ? "" : edited)
    run.record("edited.status", broken ? "No results" : "4 spaces")
    run.record("firstDown.selection", broken ? "none" : (stationary ? "0" : "1"))
    run.record("secondDown.selection", broken ? "none" : (stationary ? "0" : "2"))
    run.record("narrowed.filter", broken ? "xxat" : "at")
    run.record("narrowed.rows", broken ? "0" : "2")
    run.record("narrowed.selection", broken ? "none" : (stationary || fault == .lostIdentity ? "0" : "1"))
    run.record("narrowed.text", broken ? "" : narrowed)
    run.record("narrowed.status", broken ? "No results" : "2 spaces")
    run.record("narrowed.beforeReturn", accidental ? "Opened 1 Plans" : "Ready")
    let outcome =
        switch fault {
        case .brokenReplacement: "Ready"
        case .lostIdentity, .ignoredNavigation, .wrongDestination: "Opened 1 Personal"
        case .openedWhileEmpty: "Opened 2 Work"
        default: "Opened 1 Work"
        }
    run.record("return.outcome", outcome)
    run.record("up.selection", broken ? "none" : "0")
    run.record("up.outcome", outcome)
    let twice = fault == .doubleActivation || accidental
    run.record("press.outcome", broken ? "Ready" : (twice ? "Opened 3 Personal" : "Opened 2 Personal"))
    run.record("press.selection", broken ? "none" : "0")
    return run
}
