import AppKit
import AppKitTesting
import Testing

@MainActor
struct SelectionDeliveryTests {
    enum Change: CaseIterable { case markCaret, markAll, changeAccessibleText }

    @Test(arguments: [false, true], Change.allCases)
    func aMatchingRangeAloneCannotConfirmDelivery(textKit2: Bool, change: Change) throws {
        let editor = ComposingEditor(usingTextLayoutManager: textKit2)
        editor.isRichText = false
        editor.isVerticallyResizable = false
        editor.font = NSFont.systemFont(ofSize: 13)
        editor.string = "MMMM"
        editor.alignment = .center
        let host = try AppKitHost(editor, size: NSSize(width: 280, height: 20))
        defer { host.close() }
        let title = try host.byRole(.textArea).exactlyOne()
        try title.focusForEditing()
        editor.setSelectedRange(NSRange(location: 0, length: 0))
        editor.pending = change
        let diagnostic = expectFailure(.rejected) {
            if change == .markAll { try title.selectAllText() } else { try title.placeCaretAtCenter() }
        }
        #expect(editor.pending == nil)
        #expect(!diagnostic.contains("MMMM") && !diagnostic.contains("WMWM"))
        #expect(editor.hasMarkedText() == (change != .changeAccessibleText))
        #expect(editor.string == "MMMM")
        let reported = change == .changeAccessibleText ? "WMWM" : "MMMM"
        #expect(try host.byRole(.textArea).read().value == reported)
        let expected = change == .markAll ? NSRange(location: 0, length: 4) : NSRange(location: 2, length: 0)
        #expect(editor.selectedRange() == expected)
        #expect(try title.textSelection().range == expected)
        #expect(try title.hasFocusNow())
        try host.checkIsolation()
    }

    @Test(arguments: [false, true])
    func aCaretInsideMarkedTextCanReplaceTwoLetters(textKit2: Bool) throws {
        let view = NSTextView(usingTextLayoutManager: textKit2)
        view.isRichText = false
        view.string = "MMMM"
        let host = try AppKitHost(view)
        defer { host.close() }
        let item = try host.byRole(.textArea).exactlyOne()
        try item.focusForEditing()
        view.setMarkedText(
            "MM", selectedRange: NSRange(location: 0, length: 0),
            replacementRange: NSRange(location: 2, length: 2))
        try #require(view.hasMarkedText())
        #expect(try item.textSelection().range == NSRange(location: 2, length: 0))
        try host.insertText("x")
        #expect(view.string == "MMx")
        #expect(!view.hasMarkedText())
        try host.checkIsolation()
    }
}

private final class ComposingEditor: NSTextView {
    var pending: SelectionDeliveryTests.Change?
    private var overrideValue: String?

    override func accessibilityValue() -> String? {
        overrideValue ?? super.accessibilityValue()
    }

    override func setSelectedRange(
        _ range: NSRange, affinity: NSSelectionAffinity, stillSelecting: Bool
    ) {
        super.setSelectedRange(range, affinity: affinity, stillSelecting: stillSelecting)
        if pending == .changeAccessibleText {
            pending = nil
            overrideValue = "WMWM"
        }
        guard pending == .markCaret else { return }
        pending = nil
        setMarkedText(
            "MM", selectedRange: NSRange(location: 0, length: 0),
            replacementRange: NSRange(location: 2, length: 2))
    }

    override func selectAll(_ sender: Any?) {
        super.selectAll(sender)
        guard pending == .markAll else { return }
        pending = nil
        let all = NSRange(location: 0, length: 4)
        setMarkedText("MMMM", selectedRange: all, replacementRange: all)
    }
}
