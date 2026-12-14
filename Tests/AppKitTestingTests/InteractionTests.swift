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
        try host.getByRole(.button, name: "Go").press()
        #expect(button.performances == 1)
        #expect(receiver.senders.count == 1)
        #expect(receiver.senders.first === button)
        try host.checkIsolation()
    }

    @Test func aTogglePressChangesStateAndDoesNotRewriteAnEarlierSnapshot() throws {
        let button = NSButton(checkboxWithTitle: "Subscribe", target: nil, action: nil)
        let host = try AppKitHost(button)
        defer { host.close() }
        let before = try host.getByRole(.checkBox, name: "Subscribe")
        try before.press()
        #expect(before.value == "0")
        #expect(try host.getByRole(.checkBox).value == "1")
        try before.press()
        #expect(try host.getByRole(.checkBox).value == "0")
    }

    @Test func anActionThatOrdersAWindowFailsTheInteraction() throws {
        let receiver = Receiver()
        let button = NSButton(title: "Open", target: receiver, action: #selector(Receiver.open))
        let host = try AppKitHost(button)
        defer { host.close() }
        expectFailure(.isolation) { try host.getByRole(.button).press() }
        #expect(button.window?.isVisible == false)
    }

    @Test func liveValidationRejectsChangedTargets() throws {
        let receiver = Receiver()
        let button = NSButton(title: "Save", target: receiver, action: #selector(Receiver.receive))
        let root = NSView()
        root.addSubview(button)
        let host = try AppKitHost(root)
        defer { host.close() }
        let save = try host.getByRole(.button)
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
        expectFailure(.unsupported) { try host.getByRole(.button).press() }
        expectFailure(.unsupported) { try host.getByRole(.staticText).press() }
        expectFailure(.unsupported) { try host.getByRole(.staticText).focus() }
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
        let button = try host.getByRole(.button, name: "Find")
        expectFailure(.rejected) { try button.press() }
        #expect(element.attempts == 1)
        element.accepts = true
        try button.press()
        #expect(element.attempts == 2)
    }

    @Test func sendsRealLocalEventsPreservingRepetitionAndTheFieldDelegate() throws {
        _ = NSApplication.shared
        let window = RecordingWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 200),
                                     styleMask: .titled, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let receiver = Receiver()
        let text = NSTextField(string: "")
        text.setAccessibilityLabel("Task")
        text.delegate = receiver
        window.contentView = text
        let host = try AppKitHost(window: window)
        defer { host.close() }
        let field = try host.getByRole(.textField, name: "Task")
        expectFailure(.noFocus) { try host.typeText("a") }
        try field.focus()
        #expect(try field.hasFocus())
        try host.typeText("aaB!")
        try host.pressKey(.delete)
        #expect(window.codes == [0, 0, 0, 0, 11, 11, 18, 18, 51, 51])
        #expect(window.types == Array(repeating: [NSEvent.EventType.keyDown, .keyUp], count: 5).flatMap { $0 })
        #expect(window.shift == [false, false, false, false, true, true, true, true, false, false])
        #expect(receiver.changes == ["a", "aa", "aaB", "aaB!", "aaB"])
        #expect(try host.getByRole(.textField, name: "Task").value == "aaB")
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
        let a = try host.getByRole(.textField, name: "First")
        let b = try host.getByRole(.textField, name: "Second")
        try a.focus()
        try host.typeText("x")
        try b.focus()
        #expect(try !a.hasFocus())
        #expect(try b.hasFocus())
        try host.typeText("yy")
        expectFailure(.unsupported) { try host.typeText("zz🔥") }
        expectFailure(.unsupported) { try host.typeText("abc\n") }
        #expect(first.stringValue == "x")
        #expect(second.currentEditor()?.string == "yy")
    }

    @Test func aRefusingFirstResponderCannotPassAsFocused() throws {
        let text = RefusingField(string: "")
        let host = try AppKitHost(text)
        defer { host.close() }
        let field = try host.getByRole(.textField)
        expectFailure(.rejected) { try field.focus() }
        #expect(try !field.hasFocus())
        expectFailure(.noFocus) { try host.pressKey(.return) }
    }
}

@MainActor
private final class Receiver: NSObject, NSTextFieldDelegate {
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

private final class RecordingWindow: NSWindow {
    var codes: [UInt16] = []
    var types: [NSEvent.EventType] = []
    var shift: [Bool] = []
    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown || event.type == .keyUp {
            types.append(event.type)
            codes.append(event.keyCode)
            shift.append(event.modifierFlags.contains(.shift))
        }
        super.sendEvent(event)
    }
}
