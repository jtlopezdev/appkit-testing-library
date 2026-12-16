import AppKit
import AppKitTesting
import Testing

@MainActor
struct SelectionStabilityTests {
    @Test(arguments: [false, true], [1, 2])
    func aLiveValueReadCanMoveTheSelectionWithoutChangingTheText(textKit2: Bool, read: Int) throws {
        let editor = ChangingSelection(usingTextLayoutManager: textKit2)
        editor.isRichText = false
        editor.string = "red red"
        let host = try AppKitHost(editor)
        defer { host.close() }
        let area = try host.byRole(.textArea).exactlyOne()
        try area.focusForEditing()
        let first = NSRange(location: 0, length: 3)
        let next = NSRange(location: 4, length: 3)
        editor.setSelectedRange(first)
        try #require(try area.textSelection().range == first)
        editor.remaining = read
        let error = expectFailure(.stale) { _ = try area.textSelection() }
        #expect(!error.contains("red red"))
        #expect(editor.remaining == 0)
        #expect(editor.selectedRange() == next)
        #expect(try area.textSelection().range == next)
        #expect(try area.hasFocusNow())
        try host.typePrintableASCII("x")
        #expect(editor.string == "red x")
        try host.checkIsolation()
    }

    @Test(arguments: [false, true])
    func aFinalRangeReadCannotChangeTheMatchingEditor(textKit2: Bool) throws {
        let editor = ChangingSelection(usingTextLayoutManager: textKit2)
        editor.isRichText = false
        editor.string = "red red"
        editor.setAccessibilityLabel("First")
        let host = try AppKitHost(editor)
        defer { host.close() }
        let item = try host.byRole(.textArea, name: "First").exactlyOne()
        try item.focusForEditing()
        let selected = NSRange(location: 0, length: 3)
        editor.setSelectedRange(selected)
        try #require(try item.textSelection().range == selected)
        editor.readsUntilRename = 2
        let error = expectFailure(.stale) { _ = try item.textSelection() }
        #expect(!error.contains("red red"))
        #expect(editor.readsUntilRename == nil)
        #expect(editor.selectedRange() == selected)
        expectFailure(.stale) { _ = try item.hasFocusNow() }
        #expect(try host.byRole(.textArea, name: "Second").exactlyOne().hasFocusNow())
        try host.checkIsolation()
    }

    @Test(arguments: [1, 2])
    func aReadCanObserveASelectionWithoutAuthorizingAnotherEdit(read: Int) throws {
        let field = ChangingField(string: "red red")
        let host = try AppKitHost(field)
        defer { host.close() }
        let item = try host.byRole(.textField).exactlyOne()
        try item.focusForEditing()
        let editor = try #require(field.currentEditor() as? NSTextView)
        let selected = NSRange(location: 4, length: 3)
        editor.setSelectedRange(selected)
        field.remaining = read
        field.onRead = { field.enabledForTesting = false }
        defer { field.onRead = nil }
        #expect(try item.textSelection().range == selected)
        #expect(!field.enabledForTesting)
        #expect(try !host.byRole(.textField).read().isEnabled)
        expectFailure(.disabled) { try item.selectAllText() }
        expectFailure(.disabled) { try host.typePrintableASCII("x") }
        #expect(try item.hasFocusNow())
        #expect(editor.selectedRange() == selected && editor.string == "red red")
        try host.checkIsolation()
    }

    enum Change: CaseIterable {
        case offset, rename, scope, duplicate, focus, restrictSelection, close
    }

    @Test(arguments: Change.allCases, [1, 2])
    func aFieldStillNeedsTheSameScopeAndClientAfterReadingItsValue(change: Change, read: Int) throws {
        let field = ChangingField(string: "red red")
        let other = NSTextField(string: "red red")
        field.setAccessibilityLabel("Original")
        other.setAccessibilityLabel("Other")
        let row = NSStackView(views: [field, other])
        row.setAccessibilityElement(true)
        row.setAccessibilityRole(.group)
        row.setAccessibilityLabel("Row")
        let host = try AppKitHost(row)
        defer { host.close() }
        let group = try host.byRole(.group, name: "Row").exactlyOne()
        let item = try host.byRole(.textField, name: "Original", within: group).exactlyOne()
        try item.focusForEditing()
        let editor = try #require(field.currentEditor() as? NSTextView)
        let first = NSRange(location: 0, length: 3)
        let next = NSRange(location: 4, length: 3)
        editor.setSelectedRange(first)
        try #require(try item.textSelection().range == first)
        field.remaining = read
        field.onRead = {
            switch change {
            case .offset: editor.setSelectedRange(next)
            case .rename: field.setAccessibilityLabel("Replacement")
            case .scope: row.setAccessibilityLabel("Other row")
            case .duplicate: other.setAccessibilityLabel("Original")
            case .focus: _ = field.window?.makeFirstResponder(other)
            case .restrictSelection: field.denied = true
            case .close: host.close()
            }
        }
        defer { field.onRead = nil }
        let expected: AppKitTestError.Reason =
            switch change {
            case .duplicate: .ambiguous
            case .restrictSelection: .unsupported
            case .close: .closed
            default: .stale
            }
        let error = expectFailure(expected) { _ = try item.textSelection() }
        #expect(!error.contains("red red"))
        #expect(field.remaining == 0)
        #expect(field.stringValue == "red red" && other.stringValue == "red red")
        if change == .close {
            expectFailure(.closed) { try host.checkIsolation() }
        } else {
            #expect((field.currentEditor() === editor) == (change != .focus))
            #expect((other.currentEditor() === editor) == (change == .focus))
            if change != .focus { #expect(editor.selectedRange() == (change == .offset ? next : first)) }
            switch change {
            case .offset:
                try host.typePrintableASCII("x")
                #expect(editor.string == "red x" && other.stringValue == "red red")
            case .scope:
                expectFailure(.stale) { _ = try item.hasFocusNow() }
                #expect(try host.byRole(.textField, name: "Original").exactlyOne().hasFocusNow())
            case .rename, .duplicate:
                expectFailure(expected) { _ = try item.hasFocusNow() }
            case .focus:
                try host.typePrintableASCII("x")
                #expect(editor.string == "x" && field.stringValue == "red red")
            default:
                break
            }
            try host.checkIsolation()
        }
    }
}

private final class ChangingSelection: NSTextView {
    var remaining = 0
    var readsUntilRename: Int?

    override func accessibilitySelectedTextRange() -> NSRange {
        let result = super.accessibilitySelectedTextRange()
        if readsUntilRename == 0 {
            readsUntilRename = nil
            setAccessibilityLabel("Second")
        }
        return result
    }

    override func accessibilityValue() -> String? {
        if let left = readsUntilRename { readsUntilRename = left - 1 }
        if remaining > 0 {
            remaining -= 1
            if remaining == 0 { setSelectedRange(NSRange(location: 4, length: 3)) }
        }
        return super.accessibilityValue()
    }
}

private final class ChangingField: NSTextField {
    var remaining = 0
    var onRead: (() -> Void)?
    var denied = false
    var enabledForTesting = true
    override func isAccessibilityEnabled() -> Bool { enabledForTesting && super.isAccessibilityEnabled() }

    override func accessibilityValue() -> String? {
        let value = super.accessibilityValue()
        if remaining > 0 {
            remaining -= 1
            if remaining == 0 {
                let callback = onRead
                onRead = nil
                callback?()
            }
        }
        return value
    }

    override func isAccessibilitySelectorAllowed(_ selector: Selector) -> Bool {
        if denied && selector == #selector(NSAccessibilityProtocol.accessibilitySelectedTextRange) {
            return false
        }
        return super.isAccessibilitySelectorAllowed(selector)
    }
}
