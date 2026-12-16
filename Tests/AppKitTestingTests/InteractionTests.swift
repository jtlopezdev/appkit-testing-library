import AppKit
import AppKitTesting
import Testing

@MainActor
@Suite(.serialized)
struct InteractionTests {
    @Test func activatesAnExplicitTargetThroughTheControlExactlyOnce() throws {
        let receiver = Receiver()
        let button = CountingButton(title: "Go", target: receiver, action: #selector(Receiver.receive))
        let host = try AppKitHost(button)
        defer { host.close() }
        try host.byRole(.button, name: "Go").exactlyOne().press()
        #expect(button.performances == 1)
        #expect(receiver.senders.count == 1)
        #expect(receiver.senders.first === button)
        try host.checkIsolation()
    }

    @Test func aTogglePressChangesStateAndDoesNotRewriteAnEarlierSnapshot() throws {
        let button = NSButton(checkboxWithTitle: "Subscribe", target: nil, action: nil)
        let host = try AppKitHost(button)
        defer { host.close() }
        let before = try host.byRole(.checkBox, name: "Subscribe").exactlyOne()
        try before.press()
        #expect(before.atLookup.value == "0")
        #expect(try host.byRole(.checkBox).read().value == "1")
        try before.press()
        #expect(try host.byRole(.checkBox).read().value == "0")
    }

    @Test func anActionThatOrdersAWindowFailsTheInteraction() throws {
        let receiver = Receiver()
        let button = NSButton(title: "Open", target: receiver, action: #selector(Receiver.open))
        let host = try AppKitHost(button)
        defer { host.close() }
        expectFailure(.isolation) { try host.byRole(.button).exactlyOne().press() }
        #expect(button.window?.isVisible == false)
    }

    @Test func liveValidationRejectsChangedTargets() throws {
        let receiver = Receiver()
        let button = NSButton(title: "Save", target: receiver, action: #selector(Receiver.receive))
        let root = NSView()
        root.addSubview(button)
        let host = try AppKitHost(root)
        defer { host.close() }
        let save = try host.byRole(.button).exactlyOne()
        button.isEnabled = false
        expectFailure(.disabled) { try save.press() }
        button.isEnabled = true
        button.isHidden = true
        expectFailure(.stale) { try save.press() }
        button.isHidden = false
        button.title = "Erase"
        expectFailure(.stale) { try save.press() }
        button.removeFromSuperview()
        root.addSubview(NSButton(title: "Save", target: receiver, action: #selector(Receiver.receive)))
        expectFailure(.stale) { try save.press() }
        host.close()
        expectFailure(.closed) { try save.press() }
        #expect(receiver.senders.isEmpty)
    }

    @Test func rejectsAmbiguousRoutingAndUnsupportedActions() throws {
        let nilTarget = NSButton(title: "Open", target: nil, action: #selector(Receiver.receive))
        let root = NSStackView(views: [nilTarget, NSTextField(labelWithString: "hello")])
        let host = try AppKitHost(root)
        defer { host.close() }
        expectFailure(.unsupported) { try host.byRole(.button).exactlyOne().press() }
        expectFailure(.unsupported) { try host.byRole(.staticText).exactlyOne().press() }
        expectFailure(.unsupported) { try host.byRole(.staticText).exactlyOne().focusForEditing() }
    }

    @Test func rejectsFailedVirtualPressWithoutRetrying() throws {
        let root = NSView()
        let element = VirtualButton()
        element.setAccessibilityParent(root)
        element.setAccessibilityRole(.button)
        element.setAccessibilityEnabled(true)
        element.setAccessibilityLabel("Find")
        root.setAccessibilityChildren([element])
        let host = try AppKitHost(root)
        defer { host.close() }
        let button = try host.byRole(.button, name: "Find").exactlyOne()
        expectFailure(.rejected) { try button.press() }
        #expect(element.attempts == 1)
        element.accepts = true
        try button.press()
        #expect(element.attempts == 2)
    }

    @Test func sendsRealLocalEventsPreservingRepetitionAndTheFieldDelegate() throws {
        _ = NSApplication.shared
        let window = RecordingWindow(
            contentRect: NSRect(x: 0, y: 0, width: 400, height: 200),
            styleMask: .titled, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let receiver = Receiver()
        let text = NSTextField(string: "")
        text.setAccessibilityLabel("Task")
        text.delegate = receiver
        receiver.editor.isFieldEditor = true
        window.delegate = receiver
        window.contentView = text
        let host = try AppKitHost(window: window)
        defer { host.close() }
        let field = try host.byRole(.textField, name: "Task").exactlyOne()
        expectFailure(.noFocus) { try host.typePrintableASCII("a") }
        try field.focusForEditing()
        #expect(try field.hasFocusNow())
        try host.typePrintableASCII("aaB!")
        try host.pressKey(.delete)
        #expect(window.types.isEmpty)
        #expect(receiver.editor.codes == [0, 0, 0, 0, 11, 11, 18, 18, 51, 51])
        #expect(
            receiver.editor.types
                == Array(repeating: [NSEvent.EventType.keyDown, .keyUp], count: 5).flatMap { $0 })
        #expect(receiver.editor.shift == [false, false, false, false, true, true, true, true, false, false])
        #expect(receiver.changes == ["a", "aa", "aaB", "aaB!", "aaB"])
        #expect(try host.byRole(.textField, name: "Task").read().value == "aaB")
        #expect(text.currentEditor() === window.firstResponder)
        try host.checkIsolation()
    }

    @Test func followsTheCurrentResponderAndRejectsUnsupportedInputAtomically() throws {
        let first = NSTextField(string: "")
        let second = NSTextField(string: "")
        first.setAccessibilityLabel("First")
        second.setAccessibilityLabel("Second")
        let host = try AppKitHost(NSStackView(views: [first, second]))
        defer { host.close() }
        let a = try host.byRole(.textField, name: "First").exactlyOne()
        let b = try host.byRole(.textField, name: "Second").exactlyOne()
        try a.focusForEditing()
        try host.typePrintableASCII("x")
        try b.focusForEditing()
        #expect(try !a.hasFocusNow())
        #expect(try b.hasFocusNow())
        try host.typePrintableASCII("yy")
        expectFailure(.unsupported) { try host.typePrintableASCII("zz🔥") }
        expectFailure(.unsupported) { try host.typePrintableASCII("abc\n") }
        #expect(first.stringValue == "x")
        #expect(second.currentEditor()?.string == "yy")
    }

    @Test func aRefusingFirstResponderCannotPassAsFocused() throws {
        let text = RefusingField(string: "")
        let host = try AppKitHost(text)
        defer { host.close() }
        let field = try host.byRole(.textField).exactlyOne()
        expectFailure(.rejected) { try field.focusForEditing() }
        #expect(try !field.hasFocusNow())
        expectFailure(.noFocus) { try host.pressKey(.return) }
    }
}

@MainActor
private final class Receiver: NSObject, NSTextFieldDelegate, NSWindowDelegate {
    lazy var editor = RecordingEditor()

    func windowWillReturnFieldEditor(_ sender: NSWindow, to client: Any?) -> Any? {
        editor
    }
    var senders: [NSButton] = []
    var changes: [String] = []

    @objc func receive(_ sender: NSButton) { senders.append(sender) }
    @objc func open(_ sender: NSButton) { sender.window?.makeKeyAndOrderFront(nil) }

    func controlTextDidChange(_ obj: Notification) {
        if let editor = (obj.object as? NSControl)?.currentEditor() { changes.append(editor.string) }
    }
}

private final class CountingButton: NSButton {
    var performances = 0
    override func performClick(_ sender: Any?) {
        performances += 1
        super.performClick(sender)
    }
}

private final class RefusingField: NSTextField {
    override func becomeFirstResponder() -> Bool { false }
}

private final class VirtualButton: NSAccessibilityElement {
    var attempts = 0
    var accepts = false
    override func accessibilityPerformPress() -> Bool {
        attempts += 1
        return accepts
    }
}

private final class RecordingEditor: NSTextView {
    var codes: [UInt16] = []
    var types: [NSEvent.EventType] = []
    var shift: [Bool] = []

    override func keyDown(with event: NSEvent) {
        record(event)
        super.keyDown(with: event)
    }

    override func keyUp(with event: NSEvent) {
        record(event)
        super.keyUp(with: event)
    }

    private func record(_ event: NSEvent) {
        codes.append(event.keyCode)
        types.append(event.type)
        shift.append(event.modifierFlags.contains(.shift))
    }
}

private final class RecordingWindow: NSWindow {
    var types: [NSEvent.EventType] = []
    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown || event.type == .keyUp {
            types.append(event.type)
        }
        super.sendEvent(event)
    }
}

extension InteractionTests {
    @Test func aMovedControlIsNoLongerInItsOriginalScope() throws {
        let root = NSView()
        let footer = NSView()
        let toolbar = NSView()
        for group in [footer, toolbar] {
            root.addSubview(group)
            group.setAccessibilityElement(true)
            group.setAccessibilityRole(.group)
        }
        footer.setAccessibilityLabel("Footer")
        toolbar.setAccessibilityLabel("Toolbar")
        let receiver = Receiver()
        let button = NSButton(title: "Send", target: receiver, action: #selector(Receiver.receive))
        footer.addSubview(button)
        let host = try AppKitHost(root)
        defer { host.close() }
        let original = try host.byRole(.group, name: "Footer").exactlyOne()
        let match = try host.byRole(.button, name: "Send", within: original).exactlyOne()
        button.removeFromSuperview()
        toolbar.addSubview(button)
        let error = expectFailure(.stale) { try match.press() }
        #expect(error.contains("Footer"))
        #expect(error.contains("Send"))
        #expect(receiver.senders.isEmpty)
        let missing = expectFailure(.missing) {
            _ = try host.byRole(.button, name: "Send", within: original).exactlyOne()
        }
        #expect(missing.contains("Footer"))
        let area = try host.byRole(.group, name: "Toolbar").exactlyOne()
        try host.byRole(.button, name: "Send", within: area).exactlyOne().press()
        #expect(receiver.senders.count == 1)
    }

    @Test func aSingleMatchCannotTurnAmbiguousBeforeAnAction() throws {
        let first = NSButton(checkboxWithTitle: "Copy", target: nil, action: nil)
        let second = NSButton(checkboxWithTitle: "Copy", target: nil, action: nil)
        let root = NSView()
        root.addSubview(first)
        let host = try AppKitHost(root)
        defer { host.close() }
        let match = try host.byRole(.checkBox, name: "Copy").exactlyOne()
        root.addSubview(second)
        expectFailure(.ambiguous) { try match.press() }
        #expect(first.state == .off)
        for item in try host.byRole(.checkBox).oneOrMore() { try item.press() }
        #expect(first.state == .on)
        #expect(second.state == .on)
    }

    @Test func keyboardInputCannotEscapeTheBorrowedContentScope() throws {
        let window = makeWindow()
        defer { window.close() }
        let accessory = NSTitlebarAccessoryViewController()
        let field = NSTextField(string: "")
        field.frame = NSRect(x: 0, y: 0, width: 200, height: 30)
        accessory.view = field
        window.addTitlebarAccessoryViewController(accessory)
        let host = try AppKitHost(window: window)
        defer { host.close() }
        try #require(window.makeFirstResponder(field))
        let editor = try #require(field.currentEditor())
        #expect(window.firstResponder === editor)
        expectFailure(.noFocus) { try host.typePrintableASCII("z") }
        #expect(editor.string.isEmpty)
    }

    @Test func emptyInputAndCanonicalEquivalentsCannotBypassValidation() throws {
        let text = NSTextField(string: "")
        let host = try AppKitHost(text)
        defer { host.close() }
        try host.byRole(.textField).exactlyOne().focusForEditing()
        expectFailure(.unsupported) { try host.typePrintableASCII("xy\u{212A}") }
        #expect(text.currentEditor()?.string == "")
        host.close()
        expectFailure(.closed) { try host.typePrintableASCII("") }
    }
}

extension InteractionTests {
    @Test func rejectsACheckboxWhoseCenterIsOutsideTheCellHitRegion() throws {
        let check = NSButton(checkboxWithTitle: "Pin", target: nil, action: nil)
        let root = NSView()
        root.addSubview(check)
        let host = try AppKitHost(root)
        defer { host.close() }
        check.frame = NSRect(x: 24, y: 98, width: 100, height: 26)
        let pin = try host.byRole(.checkBox, name: "Pin").exactlyOne()
        expectFailure(.notHittable) { try pin.press(requiringCenterHit: true) }
        #expect(check.state == .off)
        check.sizeToFit()
        try pin.press(requiringCenterHit: true)
        #expect(check.state == .on)
    }

    @Test func refusesCoveredOrClippedCentersWithoutInvokingTheTarget() throws {
        let target = Receiver()
        let button = NSButton(title: "Send", target: target, action: #selector(Receiver.receive))
        let root = NSView()
        button.frame = NSRect(x: 20, y: 20, width: 120, height: 32)
        root.addSubview(button)
        let blocker = NSView(frame: button.frame)
        root.addSubview(blocker)
        let host = try AppKitHost(root)
        defer { host.close() }
        let send = try host.byRole(.button, name: "Send").exactlyOne()
        expectFailure(.notHittable) { try send.press(requiringCenterHit: true) }
        blocker.removeFromSuperview()
        button.setFrameOrigin(NSPoint(x: -100, y: 20))
        expectFailure(.notHittable) { try send.press(requiringCenterHit: true) }
        #expect(target.senders.isEmpty)
        button.setFrameOrigin(NSPoint(x: 20, y: 20))
        try send.press(requiringCenterHit: true)
        #expect(target.senders.count == 1)
    }
}

extension InteractionTests {
    @Test func respectsTheViewWhenItsCellWouldAllowAPress() throws {
        let receiver = Receiver()
        let button = DenyingButton(title: "Send", target: receiver, action: #selector(Receiver.receive))
        let host = try AppKitHost(button)
        defer { host.close() }
        let match = try host.byRole(.button).exactlyOne()
        expectFailure(.unsupported) { try match.press() }
        #expect(receiver.senders.isEmpty)
    }

    @Test func keyDownCannotRedirectKeyUpOutsideTheContentView() throws {
        _ = NSApplication.shared
        let window = RecordingWindow(
            contentRect: NSRect(x: 0, y: 0, width: 400, height: 200),
            styleMask: .titled, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let accessory = NSTitlebarAccessoryViewController()
        let field = NSTextField(string: "")
        field.frame = NSRect(x: 0, y: 0, width: 200, height: 30)
        accessory.view = field
        window.addTitlebarAccessoryViewController(accessory)
        let redirect = RedirectingView()
        redirect.destination = field
        window.contentView = redirect
        let host = try AppKitHost(window: window)
        defer { host.close() }
        try #require(window.makeFirstResponder(redirect))
        expectFailure(.noFocus) { try host.typePrintableASCII("a") }
        #expect(field.currentEditor() === window.firstResponder)
        #expect(window.types.isEmpty)
    }
}

private final class DenyingButton: NSButton {
    override func isAccessibilitySelectorAllowed(_ selector: Selector) -> Bool {
        selector != #selector(NSAccessibilityProtocol.accessibilityPerformPress)
            && super.isAccessibilitySelectorAllowed(selector)
    }
}

private final class RedirectingView: NSView {
    weak var destination: NSTextField?
    override var acceptsFirstResponder: Bool { true }
    override func keyDown(with event: NSEvent) { window?.makeFirstResponder(destination) }
}

extension InteractionTests {
    @Test func radioButtonUpdatesItsValueThroughItsActualControl() throws {
        let receiver = Receiver()
        let choice = NSButton(
            radioButtonWithTitle: "Daily", target: receiver, action: #selector(Receiver.receive))
        let host = try AppKitHost(choice)
        defer { host.close() }
        try host.byRole(.radioButton, name: "Daily").exactlyOne().press()
        #expect(try host.byRole(.radioButton).read().value == "1")
        #expect(receiver.senders.count == 1)
    }
}
