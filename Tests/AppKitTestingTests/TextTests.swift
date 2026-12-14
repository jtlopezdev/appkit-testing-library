import AppKit
import AppKitTesting
import Testing

@MainActor
struct TextTests {
    @Test func focusesAStockMultilineEditorAndPreservesReturn() throws {
        let scroll = NSTextView.scrollableTextView()
        let editor = try #require(scroll.documentView as? NSTextView)
        editor.setAccessibilityLabel("Details")
        let host = try AppKitHost(scroll)
        defer { host.close() }
        let details = try host.getByRole(.textArea, name: "Details")
        #expect(details.isEditable == true)
        #expect(details.isEnabled == editor.isAccessibilityEnabled())
        try details.focus()
        #expect(try details.hasFocus())
        try host.typeText("one")
        try host.pressKey(.return)
        try host.typeText("two")
        #expect(editor.string == "one\ntwo")
        #expect(try host.getByRole(.textArea).value == editor.string)
    }

    @Test func aSelectableReadOnlyTextViewCannotPretendToAcceptInput() throws {
        let view = NSTextView()
        view.isEditable = false
        view.isSelectable = true
        let host = try AppKitHost(view)
        defer { host.close() }
        let item = try host.getByRole(.textArea)
        #expect(item.isEditable == false)
        expectFailure(.disabled) { try item.focus() }
        #expect(try !item.hasFocus())
    }
}
