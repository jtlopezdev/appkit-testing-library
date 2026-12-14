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

extension TextTests {
    @Test func separatesSearchAndSecureFieldsBySubrole() async throws {
        let search = NSSearchField(string: "")
        let secure = NSSecureTextField(string: "hidden")
        let regular = NSTextField(string: "")
        for field in [regular, secure, search] { field.setAccessibilityLabel("Input") }
        let host = try AppKitHost(NSStackView(views: [regular, secure, search]))
        defer { host.close() }
        expectFailure(.ambiguous) { _ = try host.getByRole(.textField, name: "Input") }
        let match = try host.getByRole(.textField, name: "Input", subrole: .searchField)
        #expect(match.subrole == .searchField)
        try match.focus()
        try host.typeText("trail")
        let loaded = try await host.findByRole(.textField, subrole: .searchField)
        #expect(loaded.value == "trail")
        #expect(try host.getByRole(.textField, subrole: .secureTextField).value == nil)
        #expect(try host.queryAllByRole(.textField, subrole: .searchField).count == 1)
        #expect(try host.getAllByRole(.textField).count == 3)
        #expect(try host.debugTree().contains("AXSearchField"))
        #expect(try !host.debugTree().contains("hidden"))
    }

    @Test func honorsAnOwnerThatRestrictsAccessToCellValues() throws {
        let field = RedactedField(string: "must stay local")
        let host = try AppKitHost(field)
        defer { host.close() }
        #expect(try host.getByRole(.textField).value == nil)
    }
}

private final class RedactedField: NSTextField {
    override func isAccessibilitySelectorAllowed(_ selector: Selector) -> Bool {
        selector != #selector(NSAccessibilityProtocol.accessibilityValue)
            && super.isAccessibilitySelectorAllowed(selector)
    }
}

extension TextTests {
    @Test func searchFieldRespondsToEscapeAndReportsOpaqueAccessories() throws {
        let search = NSSearchField(string: "")
        let host = try AppKitHost(search)
        defer { host.close() }
        let field = try host.getByRole(.textField, subrole: .searchField)
        try field.focus()
        try host.typeText("needle")
        #expect(try host.getByRole(.textField).value == "needle")
        if try host.snapshot().first?.omittedChildren ?? 0 > 0 {
            expectFailure(.unsupported) { _ = try host.queryByRole(.button, within: field) }
        }
        try host.pressKey(.escape)
        #expect(try host.getByRole(.textField).value == "")
    }

    @Test func returnCommitsThroughTheExplicitFieldActionExactlyOnce() throws {
        let target = FieldTarget()
        let text = NSTextField(string: "")
        text.target = target
        text.action = #selector(FieldTarget.submit)
        let host = try AppKitHost(text)
        defer { host.close() }
        try host.getByRole(.textField).focus()
        try host.typeText("green")
        #expect(target.received.isEmpty)
        try host.pressKey(.return)
        #expect(target.received == ["green"])
    }
}

@MainActor
private final class FieldTarget: NSObject {
    var received: [String] = []
    @objc func submit(_ field: NSTextField) { received.append(field.stringValue) }
}
