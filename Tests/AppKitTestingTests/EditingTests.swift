import AppKit
import AppKitTesting
import Testing

@MainActor
@Suite(.serialized)
struct EditingTests {
    @Test func selectionPermissionRevokedByReadingTheRangePreventsASelectedTextRead() throws {
        let field = NSTextField(string: "")
        let cell = SelectionCell(textCell: "private")
        field.cell = cell
        field.isEditable = true
        field.isBezeled = true
        let host = try AppKitHost(field)
        defer { host.close() }
        let draft = try host.byRole(.textField).exactlyOne()
        cell.range = NSRange(location: 0, length: 7)
        cell.selection = "private"
        cell.afterRange = { [weak cell] in
            cell?.denied = #selector(NSAccessibilityProtocol.accessibilitySelectedText)
        }
        let failure = expectFailure(.unsupported) { _ = try draft.textSelection() }
        #expect(cell.reads == 0)
        #expect(!failure.contains("private"))
        try host.checkIsolation()
    }

    @Test func aSelectionThatMovesToTheSameTextAtAnotherOffsetIsStale() throws {
        let editor = MovingSelection()
        editor.string = "abc abc"
        let host = try AppKitHost(editor)
        defer { host.close() }
        let draft = try host.byRole(.textArea).exactlyOne()
        try draft.focusForEditing()
        editor.setSelectedRange(NSRange(location: 0, length: 3))
        try #require(try draft.textSelection().text == "abc")
        editor.afterRead = { [weak editor] in editor?.setSelectedRange(NSRange(location: 4, length: 3)) }
        expectFailure(.stale) { _ = try draft.textSelection() }
        #expect(editor.selectedRange() == NSRange(location: 4, length: 3))
        #expect(try draft.textSelection().range == NSRange(location: 4, length: 3))
        try host.checkIsolation()
    }

    @Test func aSelectionReadCannotMoveFocusAndReportTheOldCaret() throws {
        let root = NSView()
        let text = MovingSelection(frame: NSRect(x: 20, y: 70, width: 260, height: 90))
        let destination = NSTextField(frame: NSRect(x: 20, y: 20, width: 180, height: 26))
        root.addSubview(text)
        root.addSubview(destination)
        let host = try AppKitHost(root)
        defer { host.close() }
        let editor = try host.byRole(.textArea).exactlyOne()
        try editor.focusForEditing()
        text.afterRead = { _ = destination.window?.makeFirstResponder(destination) }
        expectFailure(.stale) { _ = try editor.textSelection() }
        #expect(try !editor.hasFocusNow())
        #expect(try host.byRole(.textField).exactlyOne().hasFocusNow())
        try host.checkIsolation()
    }

    @Test func selectionCannotOutliveTheOriginalValueOrView() throws {
        for replace in [false, true] {
            let root = NSView()
            let editor = MovingSelection(frame: NSRect(x: 0, y: 0, width: 300, height: 90))
            editor.string = "abc first"
            root.addSubview(editor)
            let host = try AppKitHost(root)
            defer { host.close() }
            let draft = try host.byRole(.textArea).exactlyOne()
            try draft.focusForEditing()
            editor.setSelectedRange(NSRange(location: 0, length: 3))
            editor.afterRead = { [weak editor] in
                if replace {
                    editor?.removeFromSuperview()
                } else {
                    editor?.string = "abc other"
                    editor?.setSelectedRange(NSRange(location: 0, length: 3))
                }
            }
            let message = expectFailure(.stale) { _ = try draft.textSelection() }
            #expect(!message.contains("abc"))
            try host.checkIsolation()
        }
    }

    @Test func typingEveryPrintableUSCharacterPreservesCaseAndSymbolsInBothFields() throws {
        let recorder = KeyRecorder()
        let host = try AppKitHost(recorder)
        defer { host.close() }
        try #require(recorder.window?.makeFirstResponder(recorder) == true)
        let input = String(decoding: Array(UInt8(32)...126), as: UTF8.self)
        try host.typePrintableASCII(input)
        let characters = input.flatMap { [String($0), String($0)] }
        #expect(recorder.keys.map(\.characters) == characters)
        #expect(recorder.keys.map(\.charactersIgnoringModifiers) == characters)
        #expect(recorder.keys.map(\.type) == input.flatMap { _ in [NSEvent.EventType.keyDown, .keyUp] })
        #expect(recorder.keys.allSatisfy { !$0.isARepeat && $0.modifierFlags.isSubset(of: .shift) })
        #expect(recorder.equivalents.isEmpty)
        try host.checkIsolation()
    }

    @Test func arrowFlagsAreExplicitAndConfinedToOneHost() throws {
        let first = KeyRecorder()
        let second = KeyRecorder()
        let host = try AppKitHost(first)
        let other = try AppKitHost(second)
        defer {
            host.close()
            other.close()
        }
        try #require(first.window?.makeFirstResponder(first) == true)
        try #require(second.window?.makeFirstResponder(second) == true)
        #expect(host.arrowKeyFlags == .functionAndNumericPad)
        host.arrowKeyFlags = .functionOnly
        for direction in [Key.leftArrow, .rightArrow, .upArrow, .downArrow] {
            try host.pressKey(direction, modifiers: [.option, .shift])
            try other.pressKey(direction, modifiers: [.option, .shift])
            #expect(try !host.performKeyEquivalent(direction, modifiers: .command))
        }
        #expect(first.keys.count == 8)
        #expect(first.keys.allSatisfy { $0.modifierFlags == [.option, .shift, .function] })
        #expect(first.equivalents.count == 4)
        #expect(first.equivalents.allSatisfy { $0.modifierFlags == [.command, .function] })
        #expect(first.keys.map(\.keyCode) == second.keys.map(\.keyCode))
        #expect(first.keys.map(\.characters) == second.keys.map(\.characters))
        #expect(second.keys.allSatisfy { $0.modifierFlags == [.option, .shift, .function, .numericPad] })
        try host.pressKey(.forwardDelete)
        try host.typePrintableASCII("B")
        #expect(first.keys.suffix(4).map(\.modifierFlags) == [.function, .function, .shift, .shift])
        try host.checkIsolation()
        try other.checkIsolation()
    }

    @Test func selectionReplacementUsesTheSharedEditorAndPreservesUnicode() throws {
        let field = NSTextField(string: "")
        field.setAccessibilityLabel("Tag")
        let observer = EditingObserver()
        field.delegate = observer
        let host = try AppKitHost(field)
        defer { host.close() }
        let tag = try host.byRole(.textField, name: "Tag").exactlyOne()
        try tag.focusForEditing()
        try host.insertText("冬🌙")
        #expect(observer.values == ["冬🌙"])
        let caret = try tag.textSelection()
        #expect(caret.range == NSRange(location: 3, length: 0))
        #expect(caret.text.isEmpty)
        try host.pressKey(.leftArrow, modifiers: .shift)
        let selected = try tag.textSelection()
        #expect(selected.range == NSRange(location: 1, length: 2))
        #expect(selected.text == "🌙")
        try host.insertText("é")
        #expect(observer.values == ["冬🌙", "冬é"])
        #expect(try host.byRole(.textField).read().value == "冬é")
        #expect(try tag.textSelection().range == NSRange(location: 2, length: 0))
        #expect(selected.text == "🌙")
        try host.checkIsolation()
    }

    @Test func editingKeysActOnTheSelectionWithoutSettingTheText() throws {
        let view = NSTextView()
        let host = try AppKitHost(view)
        defer { host.close() }
        let editor = try host.byRole(.textArea).exactlyOne()
        try editor.focusForEditing()
        try host.typePrintableASCII("abc")
        try host.pressKey(.leftArrow)
        try host.pressKey(.forwardDelete)
        #expect(view.string == "ab")
        try host.pressKey(.leftArrow, modifiers: .shift)
        let selected = try editor.textSelection()
        #expect(selected.range == NSRange(location: 1, length: 1))
        #expect(selected.text == "b")
        try host.insertText("界")
        #expect(view.string == "a界")
        #expect(try editor.textSelection().range == NSRange(location: 2, length: 0))
    }

    @Test func keyCodesAndSpecialCharactersReachOnlyTheFocusedView() throws {
        let recorder = KeyRecorder()
        let host = try AppKitHost(recorder)
        defer { host.close() }
        let window = try #require(recorder.window)
        try #require(window.makeFirstResponder(recorder))
        let cases: [(AppKitTesting.Key, UInt16, NSEvent.SpecialKey, NSEvent.ModifierFlags)] = [
            (.leftArrow, 123, .leftArrow, [.numericPad, .function]),
            (.rightArrow, 124, .rightArrow, [.numericPad, .function]),
            (.upArrow, 126, .upArrow, [.numericPad, .function]),
            (.downArrow, 125, .downArrow, [.numericPad, .function]),
            (.home, 115, .home, .function), (.end, 119, .end, .function),
            (.forwardDelete, 117, .deleteForward, .function),
        ]
        for (key, code, special, metadata) in cases {
            recorder.keys.removeAll()
            try host.pressKey(key, modifiers: [.shift, .option])
            #expect(recorder.keys.map(\.type) == [.keyDown, .keyUp])
            for event in recorder.keys {
                #expect(event.keyCode == code)
                #expect(event.characters == String(special.unicodeScalar))
                #expect(event.charactersIgnoringModifiers == event.characters)
                #expect(event.modifierFlags == metadata.union([.shift, .option]))
                #expect(event.windowNumber == window.windowNumber)
            }
        }
        #expect(recorder.equivalents.isEmpty)
    }

    @Test func equivalentIsProbedOnceWithNoKeyReplayEvenIfDeclined() throws {
        let recorder = KeyRecorder()
        recorder.setAccessibilityElement(true)
        recorder.setAccessibilityRole(.textArea)
        let host = try AppKitHost(recorder)
        defer { host.close() }
        expectFailure(.noFocus) { _ = try host.performKeyEquivalent(.upArrow) }
        try host.byRole(.textArea).exactlyOne().requestFirstResponder()
        expectFailure(.unsupported) { try host.pressKey(.upArrow, modifiers: .command) }
        expectFailure(.unsupported) { try host.pressKey(.home, modifiers: .capsLock) }
        expectFailure(.unsupported) { _ = try host.performKeyEquivalent(.upArrow, modifiers: .function) }
        #expect(recorder.equivalents.isEmpty)
        #expect(try !host.performKeyEquivalent(.upArrow, modifiers: .command))
        #expect(recorder.equivalents.count == 1)
        let event = try #require(recorder.equivalents.first)
        #expect(event.keyCode == 126)
        #expect(event.type == .keyDown)
        #expect(event.modifierFlags == [.command, .function, .numericPad])
        recorder.handles = true
        #expect(try host.performKeyEquivalent(.downArrow))
        #expect(recorder.equivalents.count == 2)
        #expect(recorder.keys.isEmpty)
    }

    @Test func borrowedTitleBarEditorReceivesNeitherCommitsNorKeyEquivalents() throws {
        let window = makeWindow()
        defer { window.close() }
        let accessory = NSTitlebarAccessoryViewController()
        let editor = DecliningTextView(frame: NSRect(x: 0, y: 0, width: 200, height: 30))
        accessory.view = editor
        window.addTitlebarAccessoryViewController(accessory)
        let host = try AppKitHost(window: window)
        defer { host.close() }
        try #require(window.makeFirstResponder(editor))
        expectFailure(.noFocus) { try host.insertText("入力") }
        expectFailure(.noFocus) { _ = try host.performKeyEquivalent(.leftArrow) }
        #expect(editor.deliveries.isEmpty)
        #expect(editor.equivalents == 0)
    }

    @Test func editingChecksTheFieldOwnerAgainAfterFocus() throws {
        let field = RestrictedField(string: "")
        let host = try AppKitHost(field)
        defer { host.close() }
        let element = try host.byRole(.textField).exactlyOne()
        try element.focusForEditing()
        field.enabledForTesting = false
        #expect(try !host.byRole(.textField).read().isEnabled)
        #expect(try element.hasFocusNow())
        expectFailure(.disabled) { try host.insertText("入力") }
        expectFailure(.disabled) { try host.typePrintableASCII("a") }
        expectFailure(.disabled) { try host.pressKey(.leftArrow) }
        expectFailure(.disabled) { _ = try host.performKeyEquivalent(.leftArrow) }
        #expect(field.currentEditor()?.string.isEmpty == true)
        field.enabledForTesting = true
        field.denied = #selector(NSAccessibilityProtocol.isAccessibilityEnabled)
        expectFailure(.unsupported) { try host.insertText("入力") }
        #expect(field.currentEditor()?.string.isEmpty == true)
    }

    @Test func secureAndRestrictedSelectionAccessFailsClosed() throws {
        let secret = NSSecureTextField(string: "sensitive")
        let restricted = RestrictedField(string: "confidential")
        let host = try AppKitHost(NSStackView(views: [secret, restricted]))
        defer { host.close() }
        let secure = try host.byRole(.textField, subrole: .secureTextField).exactlyOne()
        let error = expectFailure(.unsupported) { _ = try secure.textSelection() }
        #expect(!error.contains("sensitive"))
        restricted.setAccessibilityLabel("Restricted")
        let guarded = try host.byRole(.textField, name: "Restricted").exactlyOne()
        try guarded.focusForEditing()
        for selector in [
            #selector(NSAccessibilityProtocol.accessibilitySelectedText),
            #selector(NSAccessibilityProtocol.accessibilitySelectedTextRange),
            #selector(NSAccessibilityProtocol.accessibilityValue),
        ] {
            restricted.denied = selector
            let error = expectFailure(.unsupported) { _ = try guarded.textSelection() }
            #expect(!error.contains("confidential"))
        }
        restricted.removeFromSuperview()
        expectFailure(.stale) { _ = try guarded.textSelection() }
        host.close()
        expectFailure(.closed) { _ = try secure.textSelection() }
    }

    @Test func fieldEditorFollowsFocusAndNeverExposesASecureSelection() throws {
        let regular = NSTextField(string: "")
        regular.setAccessibilityLabel("First")
        let secure = NSSecureTextField(string: "")
        let host = try AppKitHost(NSStackView(views: [regular, secure]))
        defer { host.close() }
        let first = try host.byRole(.textField, name: "First").exactlyOne()
        let second = try host.byRole(.textField, subrole: .secureTextField).exactlyOne()
        try first.focusForEditing()
        try host.insertText("Visible")
        try second.focusForEditing()
        try host.insertText("Private")
        try host.pressKey(.leftArrow, modifiers: .shift)
        #expect(try second.hasFocusNow())
        #expect(secure.currentEditor()?.string == "Private")
        #expect(regular.stringValue == "Visible")
        expectFailure(.unsupported) { _ = try second.textSelection() }
        expectFailure(.unsupported) { _ = try first.textSelection() }
        try host.pressKey(.tab, modifiers: .shift)
        #expect(try first.hasFocusNow())
        #expect(try first.textSelection().text == "Visible")
    }

    @Test func respectsCellRestrictionsAndDeclinesInvalidSelectionRanges() throws {
        let field = NSTextField(string: "")
        let cell = SelectionCell(textCell: "confidential")
        field.cell = cell
        field.isEditable = true
        field.isBezeled = true
        let host = try AppKitHost(field)
        defer { host.close() }
        let element = try host.byRole(.textField).exactlyOne()
        cell.denied = #selector(NSAccessibilityProtocol.accessibilitySelectedText)
        expectFailure(.unsupported) { _ = try element.textSelection() }
        #expect(cell.reads == 0)
        cell.denied = nil
        for range in [
            NSRange(location: NSNotFound, length: 0), NSRange(location: -1, length: 0),
            NSRange(location: 1, length: -1), NSRange(location: Int.max - 1, length: 2),
        ] {
            cell.range = range
            expectFailure(.unsupported) { _ = try element.textSelection() }
        }
        #expect(cell.reads == 0)
        cell.range = NSRange(location: 1, length: 2)
        expectFailure(.unsupported) { _ = try element.textSelection() }
        #expect(cell.reads == 1)
    }

    @Test func aClientMayDeclineCommittedInputWithoutRetriesOrAssignment() throws {
        let editor = DecliningTextView()
        let host = try AppKitHost(editor)
        defer { host.close() }
        try host.byRole(.textArea).exactlyOne().focusForEditing()
        try host.insertText("🌙冬")
        #expect(editor.deliveries == ["🌙冬"])
        #expect(editor.ranges == [NSRange(location: NSNotFound, length: 0)])
        #expect(editor.string.isEmpty)
    }

    @Test func anOutOfRangeCaretOrWrongSelectedTextCannotPassAsARealSelection() throws {
        let field = NSTextField(string: "")
        let cell = SelectionCell(textCell: "A🌙e\u{301}")
        field.cell = cell
        field.isEditable = true
        field.isBezeled = true
        field.setAccessibilityLabel("Draft")
        let host = try AppKitHost(field)
        defer { host.close() }
        let draft = try host.byRole(.textField, name: "Draft").exactlyOne()
        try #require(draft.atLookup.value == "A🌙e\u{301}")
        cell.selection = ""
        for location in [6, Int.max - 1] {
            cell.range = NSRange(location: location, length: 0)
            expectFailure(.unsupported) { _ = try draft.textSelection() }
        }
        cell.selection = "🌞"
        cell.range = NSRange(location: 1, length: 2)
        let diagnostic = expectFailure(.unsupported) { _ = try draft.textSelection() }
        #expect(!diagnostic.contains("🌙"))
        #expect(!diagnostic.contains("🌞"))
        cell.selection = "🌙"
        #expect(try draft.textSelection().text == "🌙")
        cell.range = NSRange(location: 3, length: 2)
        cell.selection = "e\u{301}"
        #expect(try draft.textSelection().text.utf8.elementsEqual("e\u{301}".utf8))
        try host.checkIsolation()
    }

    @Test func committedInputRequiresAnEditableContentResponder() throws {
        let receiver = KeyRecorder()
        let host = try AppKitHost(receiver)
        defer { host.close() }
        expectFailure(.noFocus) { try host.insertText("雪") }
        try #require(receiver.window?.makeFirstResponder(receiver) == true)
        expectFailure(.unsupported) { try host.insertText("雪") }
        #expect(receiver.keys.isEmpty)
        let view = NSTextView()
        view.isEditable = false
        view.isSelectable = true
        let other = try AppKitHost(view)
        defer { other.close() }
        try #require(view.window?.makeFirstResponder(view) == true)
        expectFailure(.disabled) { try other.insertText("雪") }
        #expect(view.string.isEmpty)
    }
}

@MainActor
private final class EditingObserver: NSObject, NSTextFieldDelegate {
    var values = [String]()

    func controlTextDidChange(_ notification: Notification) {
        if let editor = (notification.object as? NSControl)?.currentEditor() {
            values.append(editor.string)
        }
    }
}

private final class KeyRecorder: NSView {
    var keys: [NSEvent] = []
    var equivalents: [NSEvent] = []
    var handles = false
    override var acceptsFirstResponder: Bool { true }
    override func keyDown(with event: NSEvent) { keys.append(event) }
    override func keyUp(with event: NSEvent) { keys.append(event) }
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        equivalents.append(event)
        return handles
    }
}

private final class RestrictedField: NSTextField {
    var denied: Selector?
    var enabledForTesting = true
    override func isAccessibilityEnabled() -> Bool { enabledForTesting }
    override func isAccessibilitySelectorAllowed(_ selector: Selector) -> Bool {
        selector != denied && super.isAccessibilitySelectorAllowed(selector)
    }
}

private final class SelectionCell: NSTextFieldCell {
    var afterRange: (() -> Void)?
    var denied: Selector?
    var reads = 0
    var range = NSRange(location: 0, length: 0)
    var selection = "not the reported length"
    override func isAccessibilitySelectorAllowed(_ selector: Selector) -> Bool {
        selector != denied && super.isAccessibilitySelectorAllowed(selector)
    }
    override func accessibilitySelectedTextRange() -> NSRange {
        let result = range
        afterRange?()
        return result
    }
    override func accessibilitySelectedText() -> String? {
        reads += 1
        return selection
    }
}

private final class MovingSelection: NSTextView {
    var afterRead: (() -> Void)?
    override func accessibilitySelectedText() -> String? {
        let result = super.accessibilitySelectedText()
        let change = afterRead
        afterRead = nil
        change?()
        return result
    }
}

private final class DecliningTextView: NSTextView {
    var equivalents = 0
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        equivalents += 1
        return true
    }
    var deliveries: [String] = []
    var ranges: [NSRange] = []
    override func insertText(_ string: Any, replacementRange: NSRange) {
        if let text = string as? String { deliveries.append(text) }
        ranges.append(replacementRange)
    }
}
