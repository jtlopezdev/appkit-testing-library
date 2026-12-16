import AppKit
import AppKitTesting
import Testing

@MainActor
struct SelectAllTests {
    enum Client: CaseIterable { case field, search, textKit1, textKit2 }

    @Test(arguments: Client.allCases)
    func replacingTheWholeSelectionUsesTheLiveEditor(_ client: Client) throws {
        let input = "🌙e\u{301}!"
        let view: NSView
        switch client {
        case .field: view = NSTextField(string: input)
        case .search: view = NSSearchField(string: input)
        case .textKit1, .textKit2:
            let text = NSTextView(usingTextLayoutManager: client == .textKit2)
            text.string = input
            text.isRichText = false
            view = text
        }
        view.setAccessibilityLabel("Name")
        let host = try AppKitHost(view)
        defer { host.close() }
        let role: NSAccessibility.Role = view is NSTextView ? .textArea : .textField
        let name = host.byRole(role, name: "Name")
        let handle = try name.exactlyOne()
        try handle.focusForEditing()
        let editor = try #require(view.window?.firstResponder as? NSTextView)
        try host.pressKey(.rightArrow, modifiers: .command)
        try #require(editor.selectedRange() == NSRange(location: 5, length: 0))
        try handle.selectAllText()
        #expect(try handle.textSelection().text.utf8.elementsEqual(input.utf8))
        #expect(editor.selectedRange() == NSRange(location: 0, length: 5))
        try host.typePrintableASCII("New")
        #expect(editor.string == "New")
        #expect(try name.read().value == "New")
        #expect(try handle.textSelection().range == NSRange(location: 3, length: 0))
        #expect(view.window?.firstResponder === editor)
        #expect(try handle.hasFocusNow())
        try host.checkIsolation()
    }
}
extension SelectAllTests {
    enum Outcome: CaseIterable { case native, refuses, partial, marked, readOnly }

    @Test(arguments: Outcome.allCases)
    func theEditorCanDeclineOrShortenTheSelection(_ outcome: Outcome) throws {
        let editor = SelectEditor()
        editor.string = "abc"
        let host = try AppKitHost(editor)
        defer { host.close() }
        let text = try host.byRole(.textArea).exactlyOne()
        try text.focusForEditing()
        editor.setSelectedRange(NSRange(location: 2, length: 0))
        editor.outcome = outcome
        switch outcome {
        case .native:
            try text.selectAllText()
            #expect(try text.textSelection().text == "abc")
        case .partial, .refuses:
            expectFailure(.rejected) { try text.selectAllText() }
            #expect(try text.textSelection().text == (outcome == .partial ? "a" : ""))
        case .marked:
            editor.setMarkedText(
                "東", selectedRange: NSRange(location: 1, length: 0),
                replacementRange: NSRange(location: NSNotFound, length: 0))
            try #require(editor.hasMarkedText())
            expectFailure(.unsupported) { try text.selectAllText() }
            #expect(editor.hasMarkedText())
        case .readOnly:
            editor.isEditable = false
            expectFailure(.disabled) { try text.selectAllText() }
        }
        #expect(editor.calls == (outcome == .marked || outcome == .readOnly ? 0 : 1))
        #expect(editor.string == (outcome == .marked ? "ab東c" : "abc"))
        #expect(try text.hasFocusNow())
        try host.checkIsolation()
    }

    @Test func switchingClientsInvalidatesTheRequestedSelectionWithoutRefocusing() throws {
        let first = NSTextField(string: "one")
        let second = NSTextField(string: "two")
        first.setAccessibilityLabel("First")
        second.setAccessibilityLabel("Second")
        let host = try AppKitHost(NSStackView(views: [first, second]))
        defer { host.close() }
        let name = try host.byRole(.textField, name: "First").exactlyOne()
        expectFailure(.noFocus) { try name.selectAllText() }
        try name.focusForEditing()
        let editor = try #require(first.currentEditor())
        try host.byRole(.textField, name: "Second").exactlyOne().focusForEditing()
        try host.pressKey(.rightArrow)
        try #require(second.currentEditor() === editor)
        expectFailure(.noFocus) { try name.selectAllText() }
        #expect(editor.selectedRange == NSRange(location: 3, length: 0))
        #expect(first.stringValue == "one" && editor.string == "two")
        #expect(second.currentEditor() === editor)
        try host.checkIsolation()
    }

    @Test func theMarkedTextCheckCannotHandSelectAllToAnotherResponder() throws {
        let root = NSView()
        let first = SelectEditor(frame: NSRect(x: 0, y: 80, width: 220, height: 60))
        first.string = "first"
        let next = NSTextField(string: "next")
        next.frame = NSRect(x: 0, y: 20, width: 220, height: 28)
        root.addSubview(first)
        root.addSubview(next)
        let host = try AppKitHost(root)
        defer { host.close() }
        let handle = try host.byRole(.textArea).exactlyOne()
        try handle.focusForEditing()
        let window = try #require(root.window)
        first.onMark = { _ = window.makeFirstResponder(next) }
        expectFailure(.noFocus) { try handle.selectAllText() }
        #expect(first.onMark == nil && first.calls == 0)
        #expect(next.currentEditor() === window.firstResponder)
        #expect(first.string == "first" && next.currentEditor()?.string == "next")
        try host.checkIsolation()
    }

    @Test func routeValidationCannotMoveAFieldOutOfItsAccessibilityScope() throws {
        let root = SearchReceiver()
        let group = NSView()
        group.setAccessibilityElement(true)
        group.setAccessibilityRole(.group)
        root.addSubview(group)
        let host = try AppKitHost(root)
        defer { host.close() }
        _ = try root.begin(in: host)
        root.setAccessibilityChildren([group])
        group.setAccessibilityChildren([try #require(root.field.cell)])
        let scope = try host.byRole(.group).exactlyOne()
        let search = try host.byRole(.textField, name: "Find", within: scope).exactlyOne()
        let editor = try #require(root.field.currentEditor())
        try #require(editor.selectedRange == NSRange(location: 3, length: 0))
        root.duringSearchCheck = { group.setAccessibilityChildren([]) }
        expectFailure(.stale) { try search.selectAllText() }
        #expect(root.duringSearchCheck == nil)
        #expect(editor.selectedRange == NSRange(location: 3, length: 0))
        #expect(editor.string == "abc" && root.field.currentEditor() === editor)
        #expect(root.searches.isEmpty)
        try host.checkIsolation()
    }

    @Test func newMarkedTextDuringRouteValidationPreventsSelectAll() throws {
        let root = SearchReceiver()
        let host = try AppKitHost(root)
        defer { host.close() }
        let search = try root.begin(in: host)
        let editor = try #require(root.field.currentEditor() as? NSTextView)
        root.duringSearchCheck = {
            editor.setMarkedText(
                "東", selectedRange: NSRange(location: 1, length: 0),
                replacementRange: NSRange(location: NSNotFound, length: 0))
        }
        expectFailure(.unsupported) { try search.selectAllText() }
        #expect(root.duringSearchCheck == nil)
        #expect(editor.hasMarkedText() && editor.string == "abc東")
        #expect(editor.markedRange() == NSRange(location: 3, length: 1))
        #expect(editor.selectedRange() == NSRange(location: 4, length: 0))
        #expect(try search.hasFocusNow())
        try host.checkIsolation()
    }

    @Test func multipleSelectionsAreLeftAlone() throws {
        let text = NSTextView()
        text.isRichText = false
        text.string = "a b c"
        let host = try AppKitHost(text)
        defer { host.close() }
        let item = try host.byRole(.textArea).exactlyOne()
        try item.focusForEditing()
        let ranges = [0, 4].map { NSValue(range: NSRange(location: $0, length: 1)) }
        text.selectedRanges = ranges
        try #require(text.selectedRanges == ranges)
        expectFailure(.unsupported) { try item.placeCaretAtCenter() }
        expectFailure(.unsupported) { try item.selectAllText() }
        #expect(text.selectedRanges == ranges)
        #expect(try item.hasFocusNow())
        try host.checkIsolation()
    }

    @Test func selectAllDoesNotActOnASecureOrDisabledField() throws {
        for secure in [false, true] {
            let field: NSTextField = secure ? NSSecureTextField() : NSTextField()
            let host = try AppKitHost(field)
            defer { host.close() }
            let handle = try host.byRole(.textField).exactlyOne()
            try handle.focusForEditing()
            try host.typePrintableASCII("sample")
            let editor = try #require(field.currentEditor())
            if !secure { field.isEnabled = false }
            let diagnostic = expectFailure(secure ? .unsupported : .disabled) {
                try handle.selectAllText()
            }
            #expect(!diagnostic.contains("sample"))
            #expect(editor.string == "sample" && editor.selectedRange == NSRange(location: 6, length: 0))
            try host.checkIsolation()
        }
    }
}

private final class SelectEditor: NSTextView {
    var calls = 0
    var outcome: SelectAllTests.Outcome = .native
    var onMark: (() -> Void)?

    override func hasMarkedText() -> Bool {
        let callback = onMark
        onMark = nil
        callback?()
        return super.hasMarkedText()
    }

    override func selectAll(_ sender: Any?) {
        calls += 1
        switch outcome {
        case .native: super.selectAll(sender)
        case .partial: setSelectedRange(NSRange(location: 0, length: 1))
        default: break
        }
    }
}
extension SelectAllTests {
    @Test func aNewDocumentLoadedWhileCheckingTheSearchTargetKeepsItsCaret() throws {
        let root = SearchReceiver()
        let host = try AppKitHost(root)
        defer { host.close() }
        let search = try root.begin(in: host)
        let editor = try #require(root.field.currentEditor() as? NSTextView)
        root.duringSearchCheck = {
            editor.insertText("new", replacementRange: NSRange(location: 0, length: 3))
        }
        expectFailure(.stale) { try search.selectAllText() }
        #expect(root.duringSearchCheck == nil)
        #expect(editor.string == "new")
        #expect(editor.selectedRange() == NSRange(location: 3, length: 0))
        #expect(try search.hasFocusNow())
        #expect(root.searches.isEmpty)
        try host.checkIsolation()
    }

    @Test(arguments: [false, true])
    func aMismatchedAXDocumentReceivesNeitherSelectionCommand(selectAll: Bool) throws {
        let text = MismatchedDocument()
        text.isRichText = false
        text.string = "a\u{212B}c"
        let host = try AppKitHost(text, size: NSSize(width: 250, height: 28))
        defer { host.close() }
        let item = try host.byRole(.textArea).exactlyOne()
        try item.focusForEditing()
        text.setSelectedRange(NSRange(location: 1, length: 0))
        let reported = try #require(item.atLookup.value)
        try #require(reported == text.string && !reported.utf16.elementsEqual(text.string.utf16))
        let message = expectFailure(.stale) {
            if selectAll { try item.selectAllText() } else { try item.placeCaretAtCenter() }
        }
        #expect(!message.contains(reported))
        #expect(text.selectedRange() == NSRange(location: 1, length: 0))
        #expect(text.commands == 0)
        #expect(try item.hasFocusNow())
        try host.checkIsolation()
    }
}

private final class MismatchedDocument: NSTextView {
    var commands = 0
    override func accessibilityValue() -> String? { "aÅc" }
    override func selectAll(_ sender: Any?) {
        commands += 1
        super.selectAll(sender)
    }
}
