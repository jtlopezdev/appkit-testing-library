import AppKit
import AppKitTesting
import Testing

/// Looking at a control's stringValue while its formatter is editing can
/// commit a partial number into the editor. Use its actual text view as the
/// independent observation while the field owns focus.
@MainActor
struct FormattedFieldTests {
    @Test(arguments: [true, false], [true, false])
    func inspectingAnEditDoesNotReformatTheNextKeystroke(continuous: Bool, commaDecimal: Bool)
        async throws
    {
        let model = Amount()
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.locale = Locale(identifier: commaDecimal ? "de_DE" : "en_US_POSIX")
        formatter.usesGroupingSeparator = true
        formatter.minimumFractionDigits = 2
        formatter.maximumFractionDigits = 2
        let field = NSTextField(string: "")
        field.setAccessibilityLabel("Amount")
        field.formatter = formatter
        field.bind(
            .value, to: model, withKeyPath: #keyPath(Amount.number),
            options: [.continuouslyUpdatesValue: continuous])
        let next = NSTextField(string: "")
        next.setAccessibilityLabel("Reference")
        let stack = NSStackView(views: [field, next])
        stack.orientation = .vertical
        field.nextKeyView = next
        next.nextKeyView = field
        let host = try AppKitHost(stack)
        defer {
            field.unbind(.value)
            host.close()
        }

        let amount = host.byRole(.textField, name: "Amount")
        let initial = try amount.exactlyOne()
        let original = commaDecimal ? "1.234,50" : "1,234.50"
        #expect(initial.atLookup.value == original)
        try initial.focusForEditing()
        let editor = try #require(field.currentEditor() as? NSTextView)
        try #require(try initial.textSelection().text == original)
        var typed = ""
        let keys = commaDecimal ? "2500,90" : "2500.90"
        let updates = [2.0, 25, 250, 2500, 2500, 2500.9, 2500.9]
        for (key, update) in zip(keys, updates) {
            try host.typePrintableASCII(String(key))
            typed.append(key)
            let caret = NSRange(location: typed.utf16.count, length: 0)
            try #require(editor.string == typed)
            try #require(editor.selectedRange() == caret)

            let fresh = try await amount.wait(for: .value(typed), timeout: .zero)
            #expect(fresh.atLookup.isFocused)
            #expect(try fresh.textSelection().range == caret)
            #expect(try initial.textSelection().text.isEmpty)
            _ = try host.snapshot()
            _ = try host.debugTree()

            try #require(field.currentEditor() === editor)
            try #require(editor.string == typed)
            try #require(editor.selectedRange() == caret)
            #expect(model.number.doubleValue == (continuous ? update : 1234.5))
        }

        try host.pressKey(.tab)
        #expect(try host.byRole(.textField, name: "Reference").exactlyOne().hasFocusNow())
        #expect(model.number.doubleValue == 2500.9)
        let committed = commaDecimal ? "2.500,90" : "2,500.90"
        #expect(try amount.read().value == committed)
        #expect(initial.atLookup.value == original)
        try host.pressKey(.shiftTab)
        #expect(try initial.hasFocusNow())
        #expect(try initial.textSelection().text == committed)
        try host.checkIsolation()
    }
}

@MainActor
private final class Amount: NSObject {
    @objc dynamic var number: NSNumber = 1234.5
}
