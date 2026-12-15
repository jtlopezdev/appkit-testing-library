// Each accepted event and the effect of its target are separate observations.
// A missing shortcut leaves the same button available for an ordinary click.
func expectedShortcuts(_ fault: Fault) -> Run {
    var run = Run(fault: fault)
    let review = fault != .missingReviewKey
    let save = fault != .missingSaveKey
    let copy = fault != .missingCopyKey
    let title = fault == .staleShortcutTitle ? "old" : "memo"
    let saved = save ? "Saved 1 " + title : "Not saved"
    let copied = fault == .duplicateShortcutCopy ? "Copied 2 memo" : "Copied 1 memo"
    run.record("shortcuts.title", "")
    run.record("review.count", "1")
    run.record("save.count", "1")
    run.record("copy.count", "1")
    run.record("dismiss.count", "1")
    run.record("typed.title", "memo")
    run.record("review.before", "No review")
    run.record("review.event", review ? "36/0/13/13" : "None")
    run.record("review.effect", review ? "Reviewed 1 memo" : "No review")
    run.record("review.title", "memo")
    run.record("save.before", "Not saved")
    run.record("save.event", save ? "1/16/115/115" : "None")
    run.record("save.effect", saved)
    run.record("save.title", "memo")
    run.record("copy.before", "No copy")
    // Command-Shift-S carried lowercase s but reported S when ignoring modifiers.
    run.record("copy.event", copy ? "1/18/115/83" : "None")
    run.record("copy.effect", copy ? copied : "No copy")
    run.record("copy.original", saved)
    run.record("escape.before", "Open")
    run.record("escape.event", "53/0/27/27")
    run.record("escape.effect", fault == .ignoredDismissal ? "Open" : "Dismissed 1")
    run.record("escape.title", "memo")
    run.record("flag.before", "Not flagged")
    run.record("flag.event", "18/18/49/33")
    run.record("flag.effect", "Flagged 1 memo")
    // Count only accepted bindings. Three cases each remove one shortcut.
    let accepted = review && save && copy ? 5 : 4
    run.record("windows.shortcuts", "\(accepted) matched, 0 missing, 0 different")
    run.record("click.before", saved)
    run.record("click.effect", "Saved \(save ? 2 : 1) " + title)
    run.record("click.title", "memo")
    return run
}

// Return offered to Review tests only its binding. In the foreground
// AppKit ends editing first and reselects the title before the next key.
func expectedShortcutRoute(_ fault: Fault, _ lane: Lane) -> [Check]? {
    guard fault.workflow == .shortcuts else { return nil }
    let committed = lane == .visible ? "1 commit memo" : "0 commits"
    let review = lane == .visible ? "Review window | 1 commit memo" : "Review editor 4+0 | 0 commits"
    let escape = lane == .visible ? "Dismiss editor 0+4 | 1 commit memo" : "Dismiss editor 4+0 | 0 commits"
    return [
        Check("typed.commit", "0 commits"),
        Check("typed.action", "No action"),
        Check("review.commit", committed),
        Check("review.input", fault == .missingReviewKey ? "No action" : review),
        Check("escape.input", escape),
        Check("click.commit", committed),
    ]
}
