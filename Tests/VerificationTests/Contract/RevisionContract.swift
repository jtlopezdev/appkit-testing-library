// The heading, search and document have different editing behavior even on
// identical keystrokes. Each range below is in UTF-16 units.
func expectedRevision(_ fault: Fault) -> Run {
    var run = Run(fault: fault)
    let heading = "🧑‍💻冬B"
    let original = "one two\n🌙 abc\nthree"
    run.record("heading.count", "1")
    run.record("find.count", "1")
    run.record("doc.count", "1")
    run.record("publish.count", "1")
    run.record("heading.initial", heading)
    run.record("find.initial", heading)
    run.record("doc.initial", original)
    run.record("heading.left", "0+0")
    run.record("heading.first", "0+5")
    run.record("heading.collapse", "0+0")
    run.record("heading.end", "7+0")
    run.record("heading.full", "0+7")
    run.record("heading.down", "7+0")
    run.record("heading.step", "6+0")
    run.record("heading.tail", "6+1")
    run.record("heading.back", "0+7")
    run.record("heading.after", "Log")
    run.record("find.tab", "0+7")
    run.record("find.down", "0+7")
    run.record("find.query", "e")
    run.record("find.preview", "3 found")
    run.record("heading.unchanged", "Log")
    run.record("doc.end", "20+0")
    run.record("doc.line", fault == .missedLineStart ? "20+0" : "15+0")
    run.record("doc.last", fault == .missedLineStart ? "20+0" : "15+5")
    run.record("doc.start", "0+0")
    run.record("doc.all", "0+20")
    run.record("doc.right", "20+0")
    run.record("doc.word", "15+5")
    let partial = fault == .partialRevision
    let veto = fault == .vetoedInitial
    let text = partial ? "one two\n🌙 abc\nHi" : (veto ? "i" : "Hi")
    run.record("doc.reverse", partial ? "15+5" : "0+20")
    run.record("doc.text", text)
    run.record("doc.caret", partial ? "17+0" : (veto ? "1+0" : "2+0"))
    run.record("doc.trace", revisionKeys)
    run.record("doc.edits", veto ? "1" : "2")
    run.record("heading.final", "Log")
    run.record("find.after", fault == .staleMatchCount ? "3 found" : (partial ? "1 found" : "0 found"))
    run.record("publish.before", "Unpublished")
    let title = fault == .publishedOldHeading ? heading : "Log"
    let published = fault == .publishedOldBody ? original : text
    run.record("revision.receipt", "Published 1 \(title) | \(published)")
    run.record("publish.after", text)
    run.record("popups.before", "Menus 0, lists 0")
    return run
}

// Only keyDown reaches this text view for Command-arrow input. The following
// two letters must still produce both phases. Record all flags and characters.
private let revisionKeys = [
    "D125/144/63233/63233", "D123/144/63234/63234", "D124/146/63235/63235",
    "D126/144/63232/63232", "D125/146/63233/63233", "D124/144/63235/63235",
    "D123/146/63234/63234", "D126/146/63232/63232",
    "D4/2/72/72", "U4/2/72/72", "D34/0/105/105", "U34/0/105/105",
].joined(separator: " ")

func expectedRevisionRoute(_ fault: Fault, _ lane: Lane) -> [Check]? {
    guard fault.workflow == .revision else { return nil }
    let other = "123/144 126/146 124/144 123/146 125/144 125/146 126/146 125/144"
    let focused = "125/144 123/144 124/146 126/144 125/146 124/144 123/146 126/146"
    var route = [
        Check("other.offers", lane == .hidden ? "None" : other),
        Check("focused.offers", lane == .hidden ? "None" : focused),
        Check(
            "heading.commands",
            [
                "moveToLeftEndOfLine:", "moveRightAndModifySelection:",
                "moveToBeginningOfDocumentAndModifySelection:", "moveToRightEndOfLine:",
                "moveToLeftEndOfLineAndModifySelection:", "moveToEndOfDocument:", "moveLeft:",
                "moveToEndOfDocumentAndModifySelection:", "moveToBeginningOfDocumentAndModifySelection:",
            ].joined(separator: " ")),
    ]
    if fault == .revisionHealthy {
        route.append(Check("heading.start", "3+0"))
        route.append(Check("heading.moved", lane == .hidden ? "0+0" : "3+0"))
        route.append(Check("heading.intercepts", lane == .hidden ? "0" : "1"))
        route.append(Check("heading.edit", lane == .hidden ? "!Log" : "Log!"))
    }
    if lane == .visible && fault == .revisionHealthy {
        route.append(Check("search.item", "true"))
        route.append(Check("search.tracking", "Menus 1, lists 0"))
        route.append(Check("combo.tracking", "Menus 1, lists 1"))
    }
    return route
}
