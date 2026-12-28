import AppKit
import AppKitTesting
import Testing

@MainActor
struct ButtonShortcutTests {
    @Test(arguments: [true, false])
    func theLastIsolationCheckCannotRerouteAShortcut(throughWindow: Bool) throws {
        _ = NSApplication.shared
        let last = try offer(throughWindow: throughWindow, changingAt: nil)
        try #require(last > 0)
        _ = try offer(throughWindow: throughWindow, changingAt: last)
    }

    private func offer(throughWindow: Bool, changingAt index: Int?) throws -> Int {
        let window = BoundaryWindow()
        defer { window.close() }
        let form = SaveForm(frame: window.contentRect(forFrameRect: window.frame))
        window.contentView = form
        let prepared = try PreparedWindow(window)
        let host = prepared.host
        defer { host.close() }
        form.save.keyEquivalent = "s"
        form.save.keyEquivalentModifierMask = .command
        let save = try host.button("Save")
        var offeredAt = 0
        window.offer = { offeredAt = window.reads }
        form.save.onOffer = { offeredAt = window.reads }
        defer {
            window.disarm()
            form.save.onOffer = nil
        }
        window.arm(at: index) { form.save.action = #selector(SaveForm.replace) }
        let result = Result {
            if throughWindow { return try save.performWindowKeyEquivalent(command: "s") }
            return try save.performKeyEquivalent(command: "s")
        }
        if index != nil {
            #expect(form.save.action == #selector(SaveForm.replace))
            #expect(throws: AppKitTestError.self) { try result.get() }
            #expect(offeredAt == 0)
            #expect(form.saved.isEmpty)
        } else {
            _ = try result.get()
        }
        return offeredAt
    }

    @Test func anotherButtonsGetterCannotRetargetTheLastWindowCheck() throws {
        let form = SaveForm()
        let foreign = SaveForm()
        let other = try AppKitHost(foreign)
        defer { other.close() }
        let host = try AppKitHost(form)
        defer { host.close() }
        form.save.keyEquivalent = "s"
        form.save.keyEquivalentModifierMask = .command
        let sibling = InspectingButton()
        form.addSubview(sibling)
        let save = try host.button("Save")
        form.changeOnValidation = {
            sibling.onSecondRead = { form.save.target = foreign }
        }
        #expect(throws: AppKitTestError.self) { _ = try save.performWindowKeyEquivalent(command: "s") }
        #expect(form.save.target === foreign)
        #expect(form.save.equivalents.isEmpty && form.saved.isEmpty && foreign.saved.isEmpty)
    }

    @Test func theWindowReceivesOneShiftedOfferWithNoFallback() throws {
        let form = SaveForm()
        let host = try AppKitHost(form)
        defer { host.close() }
        form.save.keyEquivalent = "S"
        form.save.keyEquivalentModifierMask = [.command, .shift]
        form.save.declineAfterHandling = true
        let save = try host.button("Save")
        #expect(try !save.performWindowKeyEquivalent(command: "S"))
        #expect(form.saved == [""])
        #expect(form.save.equivalents.count == 1)
        #expect(form.save.equivalents.first?.characters == "s")
        #expect(form.save.equivalents.first?.charactersIgnoringModifiers == "S")
        try host.checkIsolation()
    }

    @Test func aCompetingWindowBindingInstalledDuringValidationStopsBothButtons() throws {
        let form = SaveForm()
        let host = try AppKitHost(form)
        defer { host.close() }
        let save = try host.button("Save")
        form.save.keyEquivalent = "s"
        form.save.keyEquivalentModifierMask = .command
        let other = NSButton(title: "Other", target: form, action: #selector(SaveForm.record))
        other.keyEquivalent = "s"
        other.keyEquivalentModifierMask = .command
        form.changeOnValidation = { form.addSubview(other) }
        #expect(throws: PreparedWindow.Failure.invalidBinding) {
            _ = try save.performWindowKeyEquivalent(command: "s")
        }
        #expect(other.superview === form)
        #expect(form.saved.isEmpty && form.save.equivalents.isEmpty)
    }

    @Test func aWorkingPressDoesNotProveThatReturnCanSaveTheDraft() throws {
        let form = SaveForm()
        let host = try AppKitHost(form)
        defer { host.close() }
        let title = try host.byRole(.textField, name: "Title").exactlyOne()
        let save = try host.byRole(.button, name: "Save").exactlyOne()
        try title.focus()
        try host.typePrintableASCII("Ada")
        let editor = try #require(form.field.currentEditor())
        try #require(form.window?.defaultButtonCell === form.save.cell)
        // Offering Return only to the field editor does not visit this button.
        #expect(try !host.performKeyEquivalent(.return))
        #expect(form.saved.isEmpty)
        #expect(try save.performKeyEquivalent(.return))
        #expect(form.saved == ["Ada"])
        #expect(form.save.clicks == 1)
        #expect(try title.isFocused)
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

private final class InspectingButton: NSButton {
    var onSecondRead: (() -> Void)?
    private var reads = 0

    override var keyEquivalent: String {
        get {
            if onSecondRead != nil {
                reads += 1
                if reads == 2 {
                    let change = onSecondRead
                    onSecondRead = nil
                    change?()
                }
            }
            return super.keyEquivalent
        }
        set { super.keyEquivalent = newValue }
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
    @objc func replace(_ sender: NSButton) { saved.append("wrong action") }
}

private final class ShortcutButton: NSButton {
    var onOffer: (() -> Void)?
    var clicks = 0
    var equivalents: [NSEvent] = []
    var declineAfterHandling = false
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        onOffer?()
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
        let save = try host.byRole(.button, name: "Save").exactlyOne()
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
        let save = try host.byRole(.button, name: "Save").exactlyOne()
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
    @Test func anInertTextTitleStillLetsReturnReachTheButton() throws {
        let form = SaveForm()
        let host = try AppKitHost(form)
        defer { host.close() }
        let save = try host.byRole(.button, name: "Save").exactlyOne()
        try host.byRole(.textField, name: "Title").exactlyOne().focus()
        try host.typePrintableASCII("Ada")
        let editor = try #require(form.field.currentEditor())
        let label = NSTextField(labelWithString: "Save")
        form.save.addSubview(label)
        #expect(try save.performKeyEquivalent(.return))
        #expect(form.saved == ["Ada"])
        #expect(form.save.clicks == 1)
        #expect(form.save.equivalents.count == 1)
        #expect(form.field.currentEditor() === editor)
        #expect(try host.byRole(.textField, name: "Title").exactlyOne().isFocused)
        #expect(try host.byRole(.button, name: "Save").read().isEnabled)
        try host.checkIsolation()
    }

    enum TitleChange: CaseIterable {
        case editable, selectable, action, target, focusable, handler, child, nested, indirect
        case changedDuringValidation
    }

    @Test(arguments: TitleChange.allCases)
    func aTitleMustNeverAllowAnotherShortcutDestination(_ change: TitleChange) throws {
        let form = SaveForm()
        let host = try AppKitHost(form)
        defer { host.close() }
        let save = try host.byRole(.button, name: "Save").exactlyOne()
        let label = NSTextField(labelWithString: "Save")
        let handler = ShortcutLabel(labelWithString: "Save")
        switch change {
        case .editable: label.isEditable = true
        case .selectable: label.isSelectable = true
        case .action: label.action = #selector(SaveForm.record)
        case .target: label.target = form
        case .focusable: form.save.addSubview(FocusableLabel(labelWithString: "Other"))
        case .handler: form.save.addSubview(handler)
        case .indirect:
            let container = NSView()
            form.save.addSubview(container)
            container.addSubview(NSTextField(labelWithString: "Other"))
        case .child: label.addSubview(handler)
        case .nested: label.addSubview(NSButton())
        case .changedDuringValidation: form.changeOnValidation = { label.isEditable = true }
        }
        if change != .handler { form.save.addSubview(label) }
        if change == .changedDuringValidation {
            expectFailure(.stale) { _ = try save.performKeyEquivalent(.return) }
            #expect(label.isEditable)
        } else {
            expectFailure(.unsupported) { _ = try save.performKeyEquivalent(.return) }
        }
        #expect(handler.offers == 0)
        #expect(form.save.equivalents.isEmpty)
        #expect(form.save.clicks == 0)
        #expect(form.saved.isEmpty)
        try host.checkIsolation()
    }

    @Test(arguments: [false, true])
    func aLabelCannotInstallAShortcutDuringTheFinalInspection(inChild: Bool) throws {
        let form = SaveForm()
        let host = try AppKitHost(form)
        defer { host.close() }
        let save = try host.byRole(.button, name: "Save").exactlyOne()
        let label = ChangingLabel(labelWithString: "Save")
        let container = NSView()
        let handler = ShortcutLabel(labelWithString: "Other")
        form.save.addSubview(label)
        form.save.addSubview(container)
        let destination = inChild ? container : form.save
        form.changeOnValidation = {
            label.onRead = { destination.addSubview(handler) }
        }
        expectFailure(.stale) { _ = try save.performKeyEquivalent(.return) }
        #expect(handler.superview === destination)
        #expect(handler.offers == 0)
        #expect(form.save.equivalents.isEmpty)
        #expect(form.save.clicks == 0)
        #expect(form.saved.isEmpty)
        try host.checkIsolation()
    }

    @Test(arguments: [false, true])
    func aLabelWithABindingOnlyOnItsCellIsStillInteractive(hideAction: Bool) throws {
        let form = SaveForm()
        let host = try AppKitHost(form)
        defer { host.close() }
        let save = try host.byRole(.button, name: "Save").exactlyOne()
        let label = IndirectLabel(labelWithString: "Save")
        let cell = try #require(label.cell)
        if hideAction {
            cell.action = #selector(SaveForm.record)
            try #require(cell.action != nil)
        } else {
            cell.target = form
            try #require(cell.target === form)
        }
        try #require(label.action == nil && label.target == nil)
        form.save.addSubview(label)
        expectFailure(.unsupported) { _ = try save.performKeyEquivalent(.return) }
        #expect(form.save.equivalents.isEmpty)
        #expect(form.save.clicks == 0)
        #expect(form.saved.isEmpty)
        try host.checkIsolation()
    }

    @Test(arguments: [false, true])
    func inspectingALaterTitleCannotMakeAnEarlierLabelInteractive(changeTarget: Bool) throws {
        let form = SaveForm()
        let host = try AppKitHost(form)
        defer { host.close() }
        let save = try host.byRole(.button, name: "Save").exactlyOne()
        let title = NSTextField(labelWithString: "Save")
        let suffix = ChangingLabel(labelWithString: "draft")
        form.save.addSubview(title)
        form.save.addSubview(suffix)
        form.changeOnValidation = {
            suffix.onRead = {
                if changeTarget {
                    title.target = form
                } else {
                    title.isSelectable = true
                }
            }
        }
        expectFailure(.stale) { _ = try save.performKeyEquivalent(.return) }
        #expect(suffix.onRead == nil)
        #expect(changeTarget ? title.target === form : title.isSelectable)
        #expect(form.save.equivalents.isEmpty)
        #expect(form.save.clicks == 0)
        #expect(form.saved.isEmpty)
        #expect(try host.byRole(.button, name: "Save").read().isEnabled)
        try host.checkIsolation()
    }

    enum ButtonChange: CaseIterable { case hide, disable, duplicate }

    @Test(arguments: ButtonChange.allCases)
    func theButtonMustStillMatchAfterInspectingItsLabel(_ change: ButtonChange) throws {
        let form = SaveForm()
        let host = try AppKitHost(form)
        defer { host.close() }
        let save = try host.byRole(.button, name: "Save").exactlyOne()
        let label = ChangingLabel(labelWithString: "Save")
        form.save.addSubview(label)
        form.changeOnValidation = {
            label.onRead = {
                switch change {
                case .hide: form.save.isHidden = true
                case .disable: form.save.isEnabled = false
                case .duplicate:
                    form.addSubview(NSButton(title: "Save", target: nil, action: nil))
                }
            }
        }
        let reason: AppKitTestError.Reason =
            switch change {
            case .hide: .stale
            case .disable: .disabled
            case .duplicate: .ambiguous
            }
        expectFailure(reason) { _ = try save.performKeyEquivalent(.return) }
        #expect(label.onRead == nil)
        #expect(form.save.equivalents.isEmpty)
        #expect(form.save.clicks == 0)
        #expect(form.saved.isEmpty)
        try host.checkIsolation()
    }

    @Test func nestedKeyHandlersCannotReceiveAnOfferForTheParentButton() throws {
        let form = SaveForm()
        let host = try AppKitHost(form)
        defer { host.close() }
        let save = try host.byRole(.button, name: "Save").exactlyOne()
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
        let save = try host.byRole(.button, name: "Save").exactlyOne()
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
        expectFailure(.unsupported) {
            _ = try host.byRole(.button).exactlyOne().performKeyEquivalent(.return)
        }
        try host.checkIsolation()
    }
}

extension ButtonShortcutTests {
    @Test func commandShiftOneMatchesAnExclamationBindingOnlyWithShift() throws {
        let form = SaveForm()
        let host = try AppKitHost(form)
        defer { host.close() }
        let button = try host.byRole(.button, name: "Save").exactlyOne()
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
        let button = try host.byRole(.button, name: "Save").exactlyOne()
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
        let receiver = try host.byRole(.textArea).exactlyOne()
        try receiver.focus()
        expectFailure(.unsupported) { _ = try host.performKeyEquivalent(.return) }
        #expect(nested.equivalents.isEmpty)
        #expect(nested.clicks == 0)
        #expect(destination.saved.isEmpty)
        #expect(try receiver.isFocused)
        try host.checkIsolation()
        try other.checkIsolation()
    }
}

private final class IndirectLabel: NSTextField {
    override var target: AnyObject? {
        get { nil }
        set { super.target = newValue }
    }
    override var action: Selector? {
        get { nil }
        set { super.action = newValue }
    }
}

private final class FocusableLabel: NSTextField {
    override var acceptsFirstResponder: Bool { true }
}

private final class ChangingLabel: NSTextField {
    var onRead: (() -> Void)?

    override var acceptsFirstResponder: Bool {
        let action = onRead
        onRead = nil
        action?()
        return super.acceptsFirstResponder
    }
}

private final class ShortcutLabel: NSTextField {
    var offers = 0

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        offers += 1
        return true
    }
}

private final class ShortcutContainerView: NSView {
    override var acceptsFirstResponder: Bool { true }
}
