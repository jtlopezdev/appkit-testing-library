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
    run.record("windows.editor", "26 matched, 0 missing, 0 different")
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
    run.record("windows.review", "27 matched, 0 missing, 0 different")
    run.record("save.before", "Unsaved")
    run.record("draft.saved", "Saved 1 " + (fault == .savedOldDraft ? original : final))
    run.record("draft.afterSave", final)
    if fault == .draftHealthy {
        run.record("windows.declined", "28 matched, 0 missing, 0 different")
        // A separate first responder consumes each event without text editing,
        // tab traversal or a command handler changing the keyboard destination.
        let keys = [
            ("tab", "48/0/9/9"), ("shiftTab", "48/2/25/25"), ("delete", "51/0/127/127"),
            ("escape", "53/0/27/27"), ("return", "36/0/13/13"),
            ("left", "123/128/63234/63234"), ("right", "124/128/63235/63235"),
            ("up", "126/128/63232/63232"), ("down", "125/128/63233/63233"),
            ("home", "115/128/63273/63273"), ("end", "119/128/63275/63275"),
            ("forwardDelete", "117/128/63272/63272"), ("optionDelete", "51/8/127/127"),
            ("optionForwardDelete", "117/136/63272/63272"), ("shiftReturn", "36/2/13/13"),
            ("optionReturn", "36/8/13/13"), ("shiftHome", "115/130/63273/63273"),
            ("shiftEnd", "119/130/63275/63275"), ("extend", "124/138/63235/63235"),
            ("shiftDelete", "51/2/127/127"),
        ]
        for (index, key) in keys.enumerated() {
            run.record("keys." + key.0, "\(index + 1) D\(key.1) U\(key.1)")
        }

        // Physical US keys, in ASCII order from space through tilde. These
        // values come from the SDK's ANSI virtual key constants. A keypad
        // digit or a different modifier can produce the same final text.
        let codes = [
            49, 18, 39, 20, 21, 23, 26, 39, 25, 29, 28, 24, 43, 27, 47, 44,
            29, 18, 19, 20, 21, 23, 22, 26, 28, 25, 41, 41, 43, 24, 47, 44,
            19, 0, 11, 8, 2, 14, 3, 5, 4, 34, 38, 40, 37, 46, 45, 31,
            35, 12, 15, 1, 17, 32, 9, 13, 7, 16, 6, 33, 42, 30, 22, 27,
            50, 0, 11, 8, 2, 14, 3, 5, 4, 34, 38, 40, 37, 46, 45, 31,
            35, 12, 15, 1, 17, 32, 9, 13, 7, 16, 6, 33, 42, 30, 50,
        ]
        for (i, code) in codes.enumerated() {
            let ascii = 32 + i
            let shifted =
                switch ascii {
                case 33...38, 40...43, 58, 60, 62...90, 94, 95, 123...126: 2
                default: 0
                }
            let input = "\(code)/\(shifted)/\(ascii)/\(ascii)"
            run.record("ascii.\(ascii)", "\(keys.count + 1 + i) D\(input) U\(input)")
        }
        run.record("windows.sample", "258 matched, 0 missing, 0 different")
    }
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
