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
        let details = try host.byRole(.textArea, name: "Details").exactlyOne()
        #expect(details.atLookup.isEditable == true)
        #expect(details.atLookup.isEnabled == editor.isAccessibilityEnabled())
        try details.focusForEditing()
        #expect(try details.hasFocusNow())
        try host.typePrintableASCII("one")
        try host.pressKey(.return)
        try host.typePrintableASCII("two")
        #expect(editor.string == "one\ntwo")
        #expect(try host.byRole(.textArea).read().value == editor.string)
    }

    @Test func aSelectableReadOnlyTextViewCannotPretendToAcceptInput() throws {
        let view = NSTextView()
        view.isEditable = false
        view.isSelectable = true
        let host = try AppKitHost(view)
        defer { host.close() }
        let item = try host.byRole(.textArea).exactlyOne()
        #expect(item.atLookup.isEditable == false)
        expectFailure(.disabled) { try item.focusForEditing() }
        #expect(try !item.hasFocusNow())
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
        expectFailure(.ambiguous) { _ = try host.byRole(.textField, name: "Input").exactlyOne() }
        let match = try host.byRole(.textField, name: "Input", subrole: .searchField).exactlyOne()
        #expect(match.atLookup.subrole == .searchField)
        try match.focusForEditing()
        try host.typePrintableASCII("trail")
        let loaded = try await host.byRole(.textField, subrole: .searchField).wait()
        #expect(loaded.atLookup.value == "trail")
        #expect(try host.byRole(.textField, subrole: .secureTextField).read().value == nil)
        #expect(try host.byRole(.textField, subrole: .searchField).all().count == 1)
        #expect(try host.byRole(.textField).oneOrMore().count == 3)
        #expect(try host.debugTree().contains("AXSearchField"))
        #expect(try !host.debugTree().contains("hidden"))
    }

    @Test func honorsAnOwnerThatRestrictsAccessToCellValues() throws {
        let field = RedactedField(string: "must stay local")
        let host = try AppKitHost(field)
        defer { host.close() }
        #expect(try host.byRole(.textField).read().value == nil)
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
        let field = try host.byRole(.textField, subrole: .searchField).exactlyOne()
        try field.focusForEditing()
        try host.typePrintableASCII("needle")
        #expect(try host.byRole(.textField).read().value == "needle")
        if try host.snapshot().first?.omittedChildren ?? 0 > 0 {
            expectFailure(.unsupported) { _ = try host.byRole(.button, within: field).atMostOne() }
        }
        try host.pressKey(.escape)
        #expect(try host.byRole(.textField).read().value == "")
    }

    @Test func returnCommitsThroughTheExplicitFieldActionExactlyOnce() throws {
        let target = FieldTarget()
        let text = NSTextField(string: "")
        text.target = target
        text.action = #selector(FieldTarget.submit)
        let host = try AppKitHost(text)
        defer { host.close() }
        try host.byRole(.textField).exactlyOne().focusForEditing()
        try host.typePrintableASCII("green")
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
