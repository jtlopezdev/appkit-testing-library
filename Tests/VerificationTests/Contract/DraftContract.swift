// Each text, caret or selection and edit count is prescribed independently
// of AppKit. Offsets and lengths count UTF-16 code units. Keep the mark
// decomposed so that a silent normalization cannot pass the byte comparison.
func expectedDraft(_ fault: Fault) -> Run {
    var run = Run(fault: fault)
    let original = "A🌙e\u{301}!"
    run.record("draft.ready", "Unsaved")
    run.record("draft.count", "1")
    run.record("save.count", "1")
    run.record("draft.initial", original)

    func checkpoint(_ step: String, _ value: String, _ selection: String, _ edits: String) {
        run.record(step + ".text", value)
        run.record(step + ".selection", selection)
        run.record(step + ".edits", edits)
    }
    checkpoint("end", original, "6+0 []", "0")
    checkpoint("left", original, "5+0 []", "0")
    let mark = "3+2 [e\u{301}]"
    let pair = "1+4 [🌙e\u{301}]"
    let short = fault == .shortSelection
    checkpoint("mark", original, short ? "5+0 []" : mark, "0")
    checkpoint("pair", original, short ? mark : pair, "0")

    let final: String
    switch fault {
    case .shortSelection:
        checkpoint("replace", "A🌙B!", "4+0 []", "1")
        checkpoint("delete", "A🌙B", "4+0 []", "2")
        checkpoint("append", "A🌙B cd", "7+0 []", "5")
        checkpoint("word", "A🌙B cd", "5+2 [cd]", "5")
        final = "A🌙B tag"
        checkpoint("tag", final, "8+0 []", "8")
    case .vetoedReplacement:
        checkpoint("replace", original, pair, "0")
        checkpoint("delete", "A!", "1+0 []", "1")
        checkpoint("append", "A cd!", "4+0 []", "4")
        checkpoint("word", "A cd!", "2+2 [cd]", "4")
        final = "A tag!"
        checkpoint("tag", final, "5+0 []", "7")
    case .ignoredForwardDelete:
        checkpoint("replace", "AB!", "2+0 []", "1")
        checkpoint("delete", "AB!", "2+0 []", "1")
        checkpoint("append", "AB cd!", "5+0 []", "4")
        checkpoint("word", "AB cd!", "3+2 [cd]", "4")
        final = "AB tag!"
        checkpoint("tag", final, "6+0 []", "7")
    default:
        let missedWord = fault == .lostWordSelection
        checkpoint("replace", "AB!", "2+0 []", "1")
        checkpoint("delete", "AB", "2+0 []", "2")
        checkpoint("append", "AB cd", "5+0 []", "5")
        checkpoint("word", "AB cd", missedWord ? "5+0 []" : "3+2 [cd]", "5")
        final = missedWord ? "AB cdtag" : "AB tag"
        checkpoint("tag", final, missedWord ? "8+0 []" : "6+0 []", "8")
    }
    run.record("review.before", "No review")
    run.record("review.shortcut", "36/16/13/13")
    let review =
        switch fault {
        case .ignoredReview: "No review"
        case .reviewedOldDraft: "Reviewed 1 " + original
        case .doubleReview: "Reviewed 2 " + final
        default: "Reviewed 1 " + final
        }
    run.record("review.result", review)
    run.record("review.text", final)
    run.record("save.before", "Unsaved")
    run.record("draft.saved", "Saved 1 " + (fault == .savedOldDraft ? original : final))
    run.record("draft.afterSave", final)
    return run
}

// keyCode / device-independent flag bits shifted right 16 / UTF-16 / ignoring modifiers
let draftKeySequence = [
    "125/160/63233/63233", "123/160/63234/63234", "123/162/63234/63234", "123/162/63234/63234",
    "11/2/66/66", "117/128/63272/63272", "49/0/32/32", "8/0/99/99", "2/0/100/100",
    "123/170/63234/63234", "17/0/116/116", "0/0/97/97", "5/0/103/103",
].flatMap { ["D" + $0, "U" + $0] }.joined(separator: " ")

// XCUITest 27.2 omitted numericPad on all five arrows. Preserve the exact
// default signature above and verify this second trace without masking flags.
let functionOnlyDraftKeySequence = [
    "125/128/63233/63233", "123/128/63234/63234", "123/130/63234/63234", "123/130/63234/63234",
    "11/2/66/66", "117/128/63272/63272", "49/0/32/32", "8/0/99/99", "2/0/100/100",
    "123/138/63234/63234", "17/0/116/116", "0/0/97/97", "5/0/103/103",
].flatMap { ["D" + $0, "U" + $0] }.joined(separator: " ")
