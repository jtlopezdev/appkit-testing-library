// SPDX-FileCopyrightText: 2026 AppKitTesting contributors
// SPDX-License-Identifier: MPL-2.0

import AppKit
import AppKitTesting
import Testing

@MainActor
struct SelectionReentryTests {
    @Test(arguments: [false, true], [false, true])
    func theLastRangeGetterCanReturnTheOldOccurrence(textKit2: Bool, back: Bool) throws {
        let editor = SelectionReader(usingTextLayoutManager: textKit2)
        let word = "🦊e\u{301}界"
        let first = NSRange(location: 0, length: word.utf16.count)
        let next = NSRange(location: first.length + 1, length: first.length)
        editor.string = word + "\n" + word
        editor.setAccessibilityLabel("Message")
        let host = try AppKitHost(editor)
        defer { host.close() }
        let item = try host.byRole(.textArea, name: "Message").exactlyOne()
        try item.focus()
        editor.setSelectedRange(first)
        try #require(try item.textSelection.range == first)
        editor.beforeReturn = {
            editor.setSelectedRange(next)
            if back { editor.setSelectedRange(first) }
        }
        defer { editor.beforeReturn = nil }
        let report = expectFailure(.stale) { _ = try item.textSelection }
        #expect(!report.contains(word))
        #expect(editor.beforeReturn == nil && editor.reads == 3)
        let selected = back ? first : next
        #expect(editor.selectedRange() == selected)
        let fresh = try item.textSelection
        #expect(fresh.range == selected && fresh.text.utf16.elementsEqual(word.utf16))
        try host.typePrintableASCII("x")
        #expect(editor.string.utf16.elementsEqual((back ? "x\n" + word : word + "\nx").utf16))
    }

    @Test(arguments: [false, true])
    func aDragCanMoveBeforeTheFinalSelectionNotification(textKit2: Bool) throws {
        let editor = SelectionReader(usingTextLayoutManager: textKit2)
        editor.string = "冬 冬"
        let host = try AppKitHost(editor)
        defer { host.close() }
        let item = try host.byRole(.textArea).exactlyOne()
        try item.focus()
        let first = NSRange(location: 0, length: 1)
        let last = NSRange(location: 2, length: 1)
        editor.setSelectedRange(first)
        editor.beforeReturn = {
            editor.setSelectedRange(last, affinity: .downstream, stillSelecting: true)
        }
        defer { editor.beforeReturn = nil }
        expectFailure(.stale) { _ = try item.textSelection }
        #expect(editor.selectedRange() == last && editor.reads == 3)
        editor.setSelectedRange(last, affinity: .downstream, stillSelecting: false)
        #expect(try item.textSelection.range == last)
    }

    @Test func permissionCanBeWithdrawnByTheLastRangeGetter() throws {
        let editor = SelectionReader(usingTextLayoutManager: false)
        editor.string = "private"
        let host = try AppKitHost(editor)
        defer { host.close() }
        let item = try host.byRole(.textArea).exactlyOne()
        try item.focus()
        editor.setSelectedRange(NSRange(location: 1, length: 2))
        editor.beforeReturn = { editor.restricted = true }
        defer { editor.beforeReturn = nil }
        expectFailure(.unsupported) { _ = try item.textSelection }
        #expect(editor.restricted && editor.reads == 3)
        #expect(editor.deniedReads == 0)
    }

    @Test(arguments: [false, true])
    func aSharedFieldEditorCanChangeAndReturnDuringARead(duringLookup: Bool) throws {
        let field = SelectionField(string: "abc abc")
        field.setAccessibilityLabel("Query")
        let host = try AppKitHost(field)
        defer { host.close() }
        let item = try host.byRole(.textField, name: "Query").exactlyOne()
        try item.focus()
        let editor = try #require(field.currentEditor() as? NSTextView)
        let range = NSRange(location: 0, length: 3)
        editor.setSelectedRange(range)
        let change = {
            editor.setSelectedRange(NSRange(location: 4, length: 3))
            editor.setSelectedRange(range)
        }
        if duringLookup { field.duringLookup = change } else { field.duringRead = change }
        defer {
            field.duringLookup = nil
            field.duringRead = nil
        }
        expectFailure(.stale) { _ = try item.textSelection }
        #expect(field.duringLookup == nil && field.duringRead == nil && editor.selectedRange() == range)
        #expect(try item.textSelection.range == range)
        try host.checkIsolation()
    }

    @Test func anotherEditorsNotificationsDoNotInvalidateARead() throws {
        let first = SelectionReader(usingTextLayoutManager: false)
        first.string = "hello"
        first.setAccessibilityLabel("First")
        let other = NSTextView()
        other.string = "world"
        other.setAccessibilityLabel("Second")
        let panel = NSView()
        first.frame = NSRect(x: 10, y: 10, width: 200, height: 40)
        other.frame = NSRect(x: 10, y: 70, width: 200, height: 40)
        panel.addSubview(first)
        panel.addSubview(other)
        let host = try AppKitHost(panel)
        defer { host.close() }
        let item = try host.byRole(.textArea, name: "First").exactlyOne()
        try item.focus()
        let selected = NSRange(location: 1, length: 3)
        first.setSelectedRange(selected)
        first.beforeReturn = { other.setSelectedRange(selected) }
        defer { first.beforeReturn = nil }
        #expect(try item.textSelection.range == selected)
        #expect(other.selectedRange() == selected && first.beforeReturn == nil)
        #expect(try item.isFocused)
    }

    @Test func equalOffsetsAndEquivalentSpellingCanHideDifferentUnits() throws {
        func selection(_ text: String) throws -> Element.TextSelection {
            let view = NSTextView()
            view.string = text
            let host = try AppKitHost(view)
            defer { host.close() }
            let item = try host.byRole(.textArea).exactlyOne()
            try item.focus()
            view.setSelectedRange(NSRange(location: 0, length: 1))
            return try item.textSelection
        }
        let letter = try selection("\u{00C5}")
        let symbol = try selection("\u{212B}")
        try #require(letter.range == symbol.range && letter.text == symbol.text)
        try #require(!letter.text.utf16.elementsEqual(symbol.text.utf16))
        #expect(letter != symbol)
        #expect(letter == (try selection("\u{00C5}")))
    }
}

private final class SelectionReader: NSTextView {
    var beforeReturn: (() -> Void)?
    var reads = 0
    var restricted = false
    var deniedReads = 0
    override func isAccessibilitySelectorAllowed(_ selector: Selector) -> Bool {
        if restricted && selector == #selector(NSAccessibilityProtocol.accessibilitySelectedTextRange) {
            return false
        }
        return super.isAccessibilitySelectorAllowed(selector)
    }
    override var selectedRanges: [NSValue] {
        get {
            if restricted { deniedReads += 1 }
            return super.selectedRanges
        }
        set { super.selectedRanges = newValue }
    }

    override func accessibilitySelectedTextRange() -> NSRange {
        let result = super.accessibilitySelectedTextRange()
        if let callback = beforeReturn {
            reads += 1
            if reads == 3 {
                beforeReturn = nil
                callback()
            }
        }
        return result
    }
}

private final class SelectionField: NSTextField {
    var duringLookup: (() -> Void)?
    var duringRead: (() -> Void)?

    override func accessibilityLabel() -> String? {
        let text = super.accessibilityLabel()
        let action = duringLookup
        duringLookup = nil
        action?()
        return text
    }

    override func accessibilityValue() -> String? {
        let text = super.accessibilityValue()
        let action = duringRead
        duringRead = nil
        action?()
        return text
    }
}
