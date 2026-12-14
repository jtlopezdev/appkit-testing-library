// Independent expectations. The fixture and external app do not link these values.
func expectedSettings(_ fault: Fault) -> Run {
    var run = Run(fault: fault)
    let muted = fault == .revertedSwitch
    let outcome = muted ? "Muted 1" : (fault == .duplicatePreview ? "Played 2 at 5" : "Played 1 at 5")
    run.record("settings.ready", "No preview")
    run.record("alerts.count", "1")
    run.record("level.count", "1")
    run.record("preview.count", "1")
    run.record("alerts.initial", "0")
    run.record("level.initial", "5")
    run.record("changes.initial", "Unchanged")
    run.record("alerts.after", muted ? "0" : "1")
    run.record("alerts.effect", muted ? "Alerts off, change 1" : "Alerts on, change 1")
    run.record("level.increased", "6")
    run.record("level.effect", "Level 6, change 2")
    run.record("level.restored", "5")
    run.record("level.lastEffect", fault == .staleLevel ? "Level 6, change 2" : "Level 5, change 3")
    run.record("preview.before", "No preview")
    run.record("validation.initial", "Unchecked")
    run.record("warning.initial", "0")
    run.record("route.initial", "Press 0, double 0")
    run.record("preview.outcome", outcome)
    run.record("warning.observed", fault == .lateWarning ? "true" : "false")
    run.record("validation.finished", "Checked")
    run.record("warning.finalCount", fault == .lateWarning ? "1" : "0")
    run.record("preview.final", outcome)
    return run
}
