import AppKit
import AppKitTesting
import Testing

@MainActor
struct ButtonShortcutTests {
    @Test func aWorkingPressDoesNotProveThatReturnCanSaveTheDraft() throws {
        let form = SaveForm()
        let host = try AppKitHost(form)
        defer { host.close() }
        let title = try host.getByRole(.textField, name: "Title")
        let save = try host.getByRole(.button, name: "Save")
        try title.focus()
        try host.typeText("Ada")
        let editor = try #require(form.field.currentEditor())
        try #require(form.window?.defaultButtonCell === form.save.cell)
        // Offering Return only to the field editor does not visit this button.
        #expect(try !host.performKeyEquivalent(.return))
        #expect(form.saved.isEmpty)
        #expect(try save.performKeyEquivalent(.return))
        #expect(form.saved == ["Ada"])
        #expect(form.save.clicks == 1)
        #expect(try title.hasFocus())
        #expect(form.field.currentEditor() === editor)
        #expect(editor.string == "Ada")

        form.save.keyEquivalent = ""
        #expect(try !save.performKeyEquivalent(.return))
        #expect(form.saved == ["Ada"])
        try save.press(requiringCenterHit: true)
        #expect(form.saved == ["Ada", "Ada"])
        #expect(form.save.clicks == 2)
        try host.checkIsolation()
    }
}

private final class SaveForm: NSView {
    let field = NSTextField(string: "")
    let save = ShortcutButton(title: "Save", target: nil, action: nil)
    var saved: [String] = []
    var changeOnValidation: (() -> Void)?

    nonisolated override func responds(to selector: Selector!) -> Bool {
        if selector == #selector(record) {
            MainActor.assumeIsolated {
                let change = changeOnValidation
                changeOnValidation = nil
                change?()
            }
        }
        return super.responds(to: selector)
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        field.setAccessibilityLabel("Title")
        field.frame = NSRect(x: 20, y: 120, width: 180, height: 26)
        save.frame = NSRect(x: 20, y: 40, width: 120, height: 34)
        save.keyEquivalent = "\r"
        save.target = self
        save.action = #selector(record)
        addSubview(field)
        addSubview(save)
    }

    required init?(coder: NSCoder) { nil }

    @objc func record(_ sender: NSButton) { saved.append(field.stringValue) }
}

private final class ShortcutButton: NSButton {
    var clicks = 0
    var equivalents: [NSEvent] = []
    var declineAfterHandling = false
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        equivalents.append(event)
        let accepted = super.performKeyEquivalent(with: event)
        return !declineAfterHandling && accepted
    }
    override func performClick(_ sender: Any?) {
        clicks += 1
        super.performClick(sender)
    }
}

extension ButtonShortcutTests {
    @Test func aDeclinedKeyEquivalentMustNeverFallBackToAClickOrASecondEvent() throws {
        let form = SaveForm()
        let host = try AppKitHost(form)
        defer { host.close() }
        form.save.declineAfterHandling = true
        let save = try host.getByRole(.button, name: "Save")
        #expect(try !save.performKeyEquivalent(.return))
        #expect(form.saved == [""])
        #expect(form.save.clicks == 1)
        #expect(form.save.equivalents.count == 1)
        try host.checkIsolation()
    }

    @Test func commandLettersAndEscapeReachTheButtonOnceWithRealKeyMetadata() throws {
        let form = SaveForm()
        let host = try AppKitHost(form)
        defer { host.close() }
        let save = try host.getByRole(.button, name: "Save")
        form.save.keyEquivalent = "s"
        form.save.keyEquivalentModifierMask = .command
        #expect(try !save.performKeyEquivalent(command: "d"))
        #expect(form.saved.isEmpty)
        #expect(try save.performKeyEquivalent(command: "s"))
        #expect(form.saved == [""])
        form.save.keyEquivalent = "S"
        form.save.keyEquivalentModifierMask = [.command, .shift]
        #expect(try save.performKeyEquivalent(command: "S"))
        #expect(form.saved.count == 2)
        form.save.keyEquivalent = "\u{1B}"
        form.save.keyEquivalentModifierMask = []
        #expect(try save.performKeyEquivalent(.escape))
        #expect(form.saved.count == 3)
        expectFailure(.unsupported) { _ = try save.performKeyEquivalent(command: "é") }
        expectFailure(.unsupported) { _ = try save.performKeyEquivalent(.return, modifiers: .capsLock) }
        let events = form.save.equivalents
        #expect(events.map(\.keyCode) == [2, 1, 1, 53])
        #expect(events.map(\.characters) == ["d", "s", "s", "\u{1B}"])
        #expect(events.map(\.charactersIgnoringModifiers) == ["d", "s", "S", "\u{1B}"])
        #expect(events.map(\.modifierFlags) == [.command, .command, [.shift, .command], []])
        #expect(events.allSatisfy { $0.window === form.window && $0.type == .keyDown })
        #expect(form.save.clicks == 3)
        try host.checkIsolation()
    }
}

extension ButtonShortcutTests {
    @Test func nestedKeyHandlersCannotReceiveAnOfferForTheParentButton() throws {
        let form = SaveForm()
        let host = try AppKitHost(form)
        defer { host.close() }
        let save = try host.getByRole(.button, name: "Save")
        let container = NSView()
        form.save.addSubview(container)
        let other = ShortcutButton(title: "Other", target: form, action: #selector(SaveForm.record))
        other.keyEquivalent = "\u{1B}"
        container.addSubview(other)
        expectFailure(.unsupported) { _ = try save.performKeyEquivalent(.escape) }
        #expect(form.save.equivalents.isEmpty)
        #expect(other.equivalents.isEmpty)
        #expect(form.saved.isEmpty)
        try host.checkIsolation()
    }
}

extension ButtonShortcutTests {
    @Test func changedOrForeignBindingsCannotReceiveAKeyboardActivation() throws {
        let form = SaveForm()
        let other = SaveForm()
        let host = try AppKitHost(form)
        let foreign = try AppKitHost(other)
        defer {
            host.close()
            foreign.close()
        }
        let save = try host.getByRole(.button, name: "Save")
        form.save.target = other
        expectFailure(.isolation) { _ = try save.performKeyEquivalent(.return) }
        form.save.target = nil
        expectFailure(.unsupported) { _ = try save.performKeyEquivalent(.return) }
        form.save.target = form
        form.save.isEnabled = false
        expectFailure(.disabled) { _ = try save.performKeyEquivalent(.return) }
        form.save.isEnabled = true
        form.save.isHidden = true
        expectFailure(.stale) { _ = try save.performKeyEquivalent(.return) }
        form.save.isHidden = false
        form.changeOnValidation = { form.save.keyEquivalent = "s" }
        expectFailure(.stale) { _ = try save.performKeyEquivalent(.return) }
        #expect(form.save.keyEquivalent == "s")
        #expect(form.save.equivalents.isEmpty)
        #expect(form.saved.isEmpty)
        #expect(other.saved.isEmpty)
        try host.checkIsolation()
        try foreign.checkIsolation()
        host.close()
        expectFailure(.closed) { _ = try save.performKeyEquivalent(.return) }
    }

    @Test func virtualButtonsCannotBorrowAKeyboardRoute() throws {
        let root = NSView()
        let virtual = NSAccessibilityElement()
        virtual.setAccessibilityRole(.button)
        virtual.setAccessibilityParent(root)
        virtual.setAccessibilityEnabled(true)
        root.setAccessibilityChildren([virtual])
        let host = try AppKitHost(root)
        defer { host.close() }
        expectFailure(.unsupported) { _ = try host.getByRole(.button).performKeyEquivalent(.return) }
        try host.checkIsolation()
    }
}

extension ButtonShortcutTests {
    @Test func commandShiftOneMatchesAnExclamationBindingOnlyWithShift() throws {
        let form = SaveForm()
        let host = try AppKitHost(form)
        defer { host.close() }
        let button = try host.getByRole(.button, name: "Save")
        form.save.keyEquivalent = "!"
        form.save.keyEquivalentModifierMask = [.command, .shift]
        #expect(try !button.performKeyEquivalent(command: "1"))
        #expect(form.saved.isEmpty)
        #expect(try button.performKeyEquivalent(command: "!"))
        #expect(form.saved == [""])
        #expect(form.save.clicks == 1)
        #expect(form.save.equivalents.count == 2)
        try host.checkIsolation()
    }

    @Test func commandShiftPreservesThePhysicalAndShiftedUSCharacters() throws {
        let form = SaveForm()
        let host = try AppKitHost(form)
        defer { host.close() }
        let button = try host.getByRole(.button, name: "Save")
        // Observed from the application receiving XCUITest Command-Shift keys.
        // This Return button declines all of them, but sees each offer once.
        for character in "SE!(+_:<{" {
            #expect(try !button.performKeyEquivalent(command: character))
        }
        let keys = form.save.equivalents
        #expect(keys.map(\.characters) == ["s", "e", "1", "9", "=", "-", ";", ",", "["])
        #expect(keys.map(\.charactersIgnoringModifiers) == ["S", "E", "!", "(", "+", "_", ":", "<", "{"])
        #expect(keys.map(\.keyCode) == [1, 14, 18, 25, 24, 27, 41, 43, 33])
        #expect(keys.allSatisfy { $0.modifierFlags == [.command, .shift] })
        #expect(form.saved.isEmpty)
        #expect(form.save.clicks == 0)
        try host.checkIsolation()
    }
}

extension ButtonShortcutTests {
    @Test func aFocusedContainerCannotOfferReturnToAnUncheckedNestedButton() throws {
        let root = ShortcutContainerView()
        root.setAccessibilityElement(true)
        root.setAccessibilityRole(.textArea)
        let destination = SaveForm()
        let other = try AppKitHost(destination)
        defer { other.close() }
        let nested = ShortcutButton(title: "Save", target: destination, action: #selector(SaveForm.record))
        nested.keyEquivalent = "\r"
        nested.keyEquivalentModifierMask = []
        nested.frame = NSRect(x: 14, y: 20, width: 96, height: 40)
        root.addSubview(nested)
        let host = try AppKitHost(root)
        defer { host.close() }
        let receiver = try host.getByRole(.textArea)
        try receiver.requestFirstResponder()
        expectFailure(.unsupported) { _ = try host.performKeyEquivalent(.return) }
        #expect(nested.equivalents.isEmpty)
        #expect(nested.clicks == 0)
        #expect(destination.saved.isEmpty)
        #expect(try receiver.hasFocus())
        try host.checkIsolation()
        try other.checkIsolation()
    }
}

private final class ShortcutContainerView: NSView {
    override var acceptsFirstResponder: Bool { true }
}
