import AppKit
import AppKitTesting
import Testing

/// Supply an existing marked range through the text client. A real input
/// method, its candidate window and its choice of range need visible testing.
@MainActor
struct MarkedTextTests {
    enum Kind: CaseIterable { case field, search, textKit1, textKit2 }

    @Test(arguments: Kind.allCases, ["仮名", "e\u{301}🌙", ""])
    func commitReplacesAllMarkedTextEvenWithASmallerSelection(_ kind: Kind, replacement: String) throws {
        let view: NSView
        switch kind {
        case .field: view = NSTextField(string: "🌱orig!")
        case .search:
            let search = NSSearchField(string: "🌱orig!")
            search.sendsWholeSearchString = true
            view = search
        case .textKit1, .textKit2:
            let text = NSTextView(usingTextLayoutManager: kind == .textKit2)
            text.isRichText = false
            text.string = "🌱orig!"
            view = text
        }
        let host = try AppKitHost(view)
        defer { host.close() }
        let input = host.byRole(view is NSTextView ? .textArea : .textField)
        try input.exactlyOne().focusForEditing()
        let editor = try #require(view.window?.firstResponder as? NSTextView)
        try mark(editor, in: host)
        let item = try input.exactlyOne()
        #expect(item.atLookup.value == "🌱kana!")
        #expect(try item.textSelection().text == "an")
        try #require(editor.hasMarkedText() && editor.markedRange() == NSRange(location: 2, length: 4))

        try host.insertText(replacement)
        let updated = try input.exactlyOne()
        let expected = "🌱" + replacement + "!"
        let caret = NSRange(location: 2 + replacement.utf16.count, length: 0)
        #expect(editor.string.utf16.elementsEqual(expected.utf16))
        #expect(updated.atLookup.value?.utf16.elementsEqual(expected.utf16) == true)
        #expect(editor.selectedRange() == caret)
        #expect(try updated.textSelection().range == caret)
        #expect(!editor.hasMarkedText())
        #expect(try updated.hasFocusNow())
        #expect(view.window?.firstResponder === editor)
        if let text = view as? NSTextView {
            #expect((text.textLayoutManager != nil) == (kind == .textKit2))
        }
        try host.checkIsolation()
    }

    enum Policy: CaseIterable { case accept, declineWord, declineAll, deleteOnly, restoreOnly }

    @Test(arguments: Policy.allCases, [false, true])
    func compareValidationWithAnExplicitNativeReplacement(_ policy: Policy, textKit2: Bool) throws {
        try check(policy, textKit2: textKit2, direct: true)
        try check(policy, textKit2: textKit2, direct: false)
    }

    private func check(_ policy: Policy, textKit2: Bool, direct: Bool) throws {
        let text = NSTextView(usingTextLayoutManager: textKit2)
        text.isRichText = false
        text.string = "🌱orig!"
        let host = try AppKitHost(text)
        defer { host.close() }
        if direct {
            try #require(text.window?.makeFirstResponder(text) == true)
        } else {
            try host.byRole(.textArea).exactlyOne().focusForEditing()
        }
        try mark(text, in: host)
        let log = ValidationLog(policy)
        text.delegate = log
        defer { text.delegate = nil }

        try #require((text.textLayoutManager != nil) == textKit2)
        if direct {
            text.insertText("仮名", replacementRange: text.markedRange())
        } else {
            try host.insertText("仮名")
        }
        let after = text.textLayoutManager != nil
        // These include surprising native outcomes on macOS 27.2.1. Check
        // both paths against the same literal observations before AX reads.
        let marked = NSRange(location: 2, length: 4)
        let selected = NSRange(location: 3, length: 2)
        let (expected, range, changes): (String, NSRange, Int) =
            switch policy {
            case .accept: ("🌱仮名!", NSRange(location: 4, length: 0), 1)
            case .declineWord: ("🌱kana!", NSRange(location: 6, length: 0), 1)
            case .declineAll: ("🌱kana!", selected, 0)
            case .deleteOnly: ("🌱!", NSRange(location: 2, length: 0), 0)
            case .restoreOnly: ("🌱kkanaa!", NSRange(location: 7, length: 0), 1)
            }
        if policy == .accept {
            #expect(log.requests == ["仮名"])
            #expect(log.ranges == [marked])
            #expect(log.engines == [textKit2])
        } else {
            let removed = policy == .declineWord || policy == .deleteOnly
            #expect(log.requests == ["仮名", "", "kana"])
            #expect(log.ranges == [marked, marked, removed ? NSRange(location: 2, length: 0) : selected])
            #expect(log.engines == [textKit2, textKit2, textKit2 && removed])
        }
        #expect(log.engines.last == after)
        #expect(log.changes == changes)
        #expect(text.string == expected)
        #expect(text.selectedRange() == range)
        #expect(!text.hasMarkedText())
        if !direct {
            let final = try host.byRole(.textArea).exactlyOne()
            #expect(final.atLookup.value == expected)
            #expect(try final.textSelection().range == range)
            #expect((text.textLayoutManager != nil) == after)
        }
        #expect(text.window?.firstResponder === text)
        try host.checkIsolation()
    }

    private func mark(_ editor: NSTextView, in host: AppKitHost) throws {
        try #require(editor.string == "🌱orig!")
        editor.setSelectedRange(NSRange(location: 2, length: 4))
        editor.setMarkedText(
            "kana", selectedRange: NSRange(location: 1, length: 2),
            replacementRange: NSRange(location: NSNotFound, length: 0))
        try #require(editor.hasMarkedText())
        try #require(editor.markedRange() == NSRange(location: 2, length: 4))
        try #require(editor.selectedRange() == NSRange(location: 3, length: 2))
        try host.checkIsolation()
    }
}

@MainActor
private final class ValidationLog: NSObject, NSTextViewDelegate {
    let policy: MarkedTextTests.Policy
    var requests: [String?] = []
    var ranges: [NSRange] = []
    var engines: [Bool] = []
    var changes = 0

    init(_ policy: MarkedTextTests.Policy) { self.policy = policy }

    func textView(
        _ textView: NSTextView, shouldChangeTextIn range: NSRange, replacementString string: String?
    ) -> Bool {
        requests.append(string)
        ranges.append(range)
        engines.append(textView.textLayoutManager != nil)
        switch policy {
        case .accept: return true
        case .declineWord: return string != "仮名"
        case .declineAll: return false
        case .deleteOnly: return string == ""
        case .restoreOnly: return string == "kana"
        }
    }

    func textDidChange(_ notification: Notification) { changes += 1 }
}
