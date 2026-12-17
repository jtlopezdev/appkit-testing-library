import AppKit
import AppKitTesting
import Testing

@MainActor
struct CommandNavigationTests {
    @Test func theComboBoxListCannotOpenFromItsSharedEditor() throws {
        let combo = NSComboBox()
        combo.addItems(withObjectValues: ["One", "Two", "Three"])
        combo.stringValue = "One"
        let host = try AppKitHost(combo)
        defer { host.close() }
        let owner = MenuEditorOwner()
        let window = try #require(combo.window)
        window.delegate = owner
        defer { window.delegate = nil }
        try #require(window.makeFirstResponder(combo))
        try #require(combo.currentEditor() === owner.editor)
        try #require(window.firstResponder === owner.editor)
        expectFailure(.unsupported) { try host.pressKey(.downArrow) }
        expectFailure(.unsupported) { _ = try host.performKeyEquivalent(.downArrow) }
        #expect(owner.editor.events == 0)
        #expect(owner.editor.string == "One")
        #expect(window.firstResponder === owner.editor)
        try host.pressKey(.downArrow, modifiers: .shift)
        #expect(owner.editor.events == 2)
        try host.checkIsolation()
    }

    @Test func aSearchMenuShortcutCannotReachTheFieldEditor() throws {
        let field = NSSearchField(string: "untouched")
        let menu = NSMenu()
        menu.addItem(withTitle: "Marker", action: nil, keyEquivalent: "")
        field.searchMenuTemplate = menu
        let host = try AppKitHost(field)
        defer { host.close() }
        let owner = MenuEditorOwner()
        let window = try #require(field.window)
        window.delegate = owner
        defer { window.delegate = nil }
        let element = try host.byRole(.textField, subrole: .searchField).exactlyOne()
        try element.focus()
        // Require our inert receiver before offering a menu-bound key.
        try #require(field.currentEditor() === owner.editor)
        try #require(window.firstResponder === owner.editor)
        try #require(field.searchMenuTemplate != nil)
        expectFailure(.unsupported) { try host.pressKey(.downArrow, modifiers: .command) }
        expectFailure(.unsupported) { _ = try host.performKeyEquivalent(.downArrow, modifiers: .command) }
        #expect(owner.editor.events == 0)
        #expect(try element.isFocused)
        #expect(owner.editor.string == "untouched")
        try host.pressKey(.downArrow, modifiers: [.command, .shift])
        #expect(owner.editor.events == 1)
        try host.checkIsolation()
    }

    @Test func commandArrowsDeliverOnlyTheMeasuredKeyDownPhase() throws {
        let editor = NavigationRecorder()
        editor.string = "kept"
        let host = try AppKitHost(editor)
        defer { host.close() }
        host.arrowKeysIncludeNumericPad = false
        try host.byRole(.textArea).exactlyOne().focus()
        try host.pressKey(.rightArrow, modifiers: .command)
        try host.pressKey(.leftArrow, modifiers: [.shift, .command])
        #expect(editor.events.map(\.type) == [.keyDown, .keyDown])
        #expect(editor.events.map(\.keyCode) == [124, 123])
        #expect(
            editor.events.map(\.modifierFlags) == [[.function, .command], [.function, .shift, .command]])
        #expect(editor.offers == 0)
        #expect(editor.selectedRange() == NSRange(location: 0, length: 4))
        try host.typePrintableASCII("x")
        #expect(editor.events.map(\.type) == [.keyDown, .keyDown, .keyDown, .keyUp])
        #expect(editor.string == "x")
        try host.checkIsolation()
    }

    @Test func reversingACommandSelectionExtendsFromTheOppositeEdge() throws {
        let field = NSTextField(string: "🧑‍💻冬B")
        let host = try AppKitHost(field)
        defer { host.close() }
        let item = try host.byRole(.textField).exactlyOne()
        try item.focus()
        try host.pressKey(.rightArrow, modifiers: .command)
        try host.pressKey(.leftArrow)
        #expect(try item.textSelection.range == NSRange(location: 6, length: 0))
        try host.pressKey(.downArrow, modifiers: [.command, .shift])
        #expect(try item.textSelection.text == "B")
        try host.pressKey(.upArrow, modifiers: [.command, .shift])
        #expect(try item.textSelection.range == NSRange(location: 0, length: 7))
        #expect(try item.textSelection.text == "🧑‍💻冬B")
        try host.typePrintableASCII("x")
        #expect(try host.byRole(.textField).read().value == "x")
        try host.checkIsolation()
    }

    @Test(arguments: [true, false])
    func lineAndDocumentNavigationUseTheLiveTextSystem(includeNumericPad: Bool) throws {
        let view = NSTextView()
        view.string = "one two\n🌙 abc\nthree"
        let host = try AppKitHost(view)
        defer { host.close() }
        host.arrowKeysIncludeNumericPad = includeNumericPad
        let editor = try host.byRole(.textArea).exactlyOne()
        try editor.focus()
        func move(_ key: AppKitHost.Key, shift: Bool, to range: NSRange, selecting text: String) throws {
            try host.pressKey(key, modifiers: shift ? [.command, .shift] : .command)
            let selection = try editor.textSelection
            #expect(selection.range == range)
            #expect(selection.text == text)
            #expect(view.selectedRange() == range)
            #expect(view.window?.firstResponder === view)
        }
        try move(.downArrow, shift: false, to: NSRange(location: 20, length: 0), selecting: "")
        try move(.leftArrow, shift: false, to: NSRange(location: 15, length: 0), selecting: "")
        try move(.rightArrow, shift: true, to: NSRange(location: 15, length: 5), selecting: "three")
        try move(.upArrow, shift: false, to: NSRange(location: 0, length: 0), selecting: "")
        try move(.downArrow, shift: true, to: NSRange(location: 0, length: 20), selecting: view.string)
        try move(.rightArrow, shift: false, to: NSRange(location: 20, length: 0), selecting: "")
        try move(.leftArrow, shift: true, to: NSRange(location: 15, length: 5), selecting: "three")
        try move(.upArrow, shift: true, to: NSRange(location: 0, length: 20), selecting: view.string)
        try host.typePrintableASCII("Hi")
        #expect(view.string == "Hi")
        #expect(try editor.textSelection.range == NSRange(location: 2, length: 0))
        try host.checkIsolation()
    }

    @Test(arguments: [true, false])
    func aPrefilledFieldCanBeReplacedThroughTheSharedEditor(search: Bool) throws {
        let initial = "one 🌙 abc"
        let field = search ? NSSearchField(string: initial) : NSTextField(string: initial)
        let host = try AppKitHost(field)
        defer { host.close() }
        let element = try host.byRole(.textField).exactlyOne()
        try element.focus()
        let editor = try #require(field.currentEditor() as? NSTextView)
        try host.pressKey(.rightArrow, modifiers: .command)
        #expect(try element.textSelection.range == NSRange(location: 10, length: 0))
        try host.pressKey(.leftArrow, modifiers: [.command, .shift])
        #expect(try element.textSelection.text == initial)
        try host.typePrintableASCII("x")
        #expect(editor.string == "x")
        #expect(try host.byRole(.textField).read().value == "x")
        #expect(field.currentEditor() === editor)
        try host.checkIsolation()
    }

    @Test func commandNavigationDoesNotGrantAccessToArbitraryCommandKeys() throws {
        let field = NSTextField(string: "kept")
        let host = try AppKitHost(field)
        defer { host.close() }
        try host.byRole(.textField).exactlyOne().focus()
        let editor = try #require(field.currentEditor() as? NSTextView)
        let range = editor.selectedRange()
        for key: AppKitHost.Key in [
            .delete, .forwardDelete, .tab, .escape, .return, .home, .end,
        ] {
            expectFailure(.unsupported) { try host.pressKey(key, modifiers: .command) }
        }
        expectFailure(.unsupported) { try host.pressKey(.tab, modifiers: [.command, .shift]) }
        for modifiers: NSEvent.ModifierFlags in [
            [.command, .option], [.command, .control], [.command, .function],
        ] {
            expectFailure(.unsupported) { try host.pressKey(.rightArrow, modifiers: modifiers) }
        }
        #expect(editor.string == "kept")
        #expect(editor.selectedRange() == range)
        #expect(field.window?.firstResponder === editor)
        try host.checkIsolation()
    }

    @Test func aCommandArrowNeedsAnEditableClientInTheHost() throws {
        let view = NSTextView()
        view.string = "original"
        view.isEditable = false
        view.isSelectable = true
        let host = try AppKitHost(view)
        defer { host.close() }
        try #require(view.window?.makeFirstResponder(view) == true)
        let initial = view.selectedRange()
        expectFailure(.disabled) { try host.pressKey(.downArrow, modifiers: [.command, .shift]) }
        #expect(view.selectedRange() == initial)
        #expect(view.string == "original")
        try host.checkIsolation()

        let field = NSTextField(string: "kept")
        let second = try AppKitHost(field)
        defer { second.close() }
        try second.byRole(.textField).exactlyOne().focus()
        let editor = try #require(field.currentEditor() as? NSTextView)
        field.isEditable = false
        let range = editor.selectedRange()
        expectFailure(.disabled) { try second.pressKey(.rightArrow, modifiers: .command) }
        #expect(editor.selectedRange() == range)
        #expect(editor.string == "kept")
        try second.checkIsolation()
    }
}

@MainActor
private final class MenuEditorOwner: NSObject, NSWindowDelegate {
    let editor = InertEditor()
    func windowWillReturnFieldEditor(_ sender: NSWindow, to client: Any?) -> Any? {
        editor.isFieldEditor = true
        return editor
    }

    final class InertEditor: NSTextView {
        var events = 0
        override func keyDown(with event: NSEvent) { events += 1 }
        override func keyUp(with event: NSEvent) { events += 1 }
        override func performKeyEquivalent(with event: NSEvent) -> Bool {
            events += 1
            return true
        }
    }
}

private final class NavigationRecorder: NSTextView {
    var events: [NSEvent] = []
    var offers = 0

    override func keyDown(with event: NSEvent) {
        events.append(event)
        super.keyDown(with: event)
    }

    override func keyUp(with event: NSEvent) {
        events.append(event)
        super.keyUp(with: event)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        offers += 1
        return true
    }
}
