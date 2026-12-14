import AppKit
import AppKitTesting
import Testing

@MainActor
struct KeyboardBoundaryTests {
    @Test func aNestedCustomViewCannotBypassTheReadOnlyOwner() throws {
        let root = NSView()
        let stepper = InertStepper()
        let child = InertChild()
        child.setAccessibilityElement(true)
        child.setAccessibilityRole(.button)
        child.setAccessibilityEnabled(true)
        root.addSubview(stepper)
        stepper.addSubview(child)
        root.setAccessibilityChildren([child])
        let host = try AppKitHost(root)
        defer { host.close() }
        let item = try host.getByRole(.button)
        expectFailure(.unsupported) { try item.performAccessibilityPress() }
        try #require(child.window?.makeFirstResponder(child) == true)
        expectFailure(.unsupported) { try host.pressKey(.return) }
        #expect(child.calls == 0)
        try host.checkIsolation()
    }

    @Test func aFirstResponderCannotBypassReadOnlyActivationThroughKeys() throws {
        // These inert subclasses only count calls. None invokes the AppKit
        // implementations that can stop the test process.
        for control: NSControl in [InertStepper(), InertSegments()] {
            let host = try AppKitHost(control)
            defer { host.close() }
            control.tag = 0
            try #require(control.window?.makeFirstResponder(control) == true)
            try #require(control.window?.firstResponder === control)
            expectFailure(.unsupported) { try host.pressKey(.upArrow) }
            expectFailure(.unsupported) { try host.typeText(" ") }
            expectFailure(.unsupported) { _ = try host.performKeyEquivalent(.downArrow) }
            #expect(control.tag == 0)
            try host.checkIsolation()
        }
    }

    @Test func aFieldEditorWithoutACurrentOwnerCannotAcceptInput() throws {
        let editor = NSTextView()
        editor.isFieldEditor = true
        let host = try AppKitHost(editor)
        defer { host.close() }
        try #require(editor.window?.makeFirstResponder(editor) == true)
        try #require(editor.delegate == nil)
        expectFailure(.noFocus) { try host.typeText("x") }
        expectFailure(.noFocus) { try host.insertText("π") }
        #expect(editor.string.isEmpty)
        try host.checkIsolation()
    }

    @Test func inputToAnEnabledControlCannotRunAnActionInAnotherHost() throws {
        let control = KeyControl()
        let receiver = KeyboardTarget()
        let other = try AppKitHost(receiver)
        let host = try AppKitHost(control)
        defer {
            host.close()
            other.close()
        }
        try #require(control.window?.makeFirstResponder(control) == true)
        control.target = receiver
        control.action = #selector(KeyboardTarget.take)
        control.tag = 0
        expectFailure(.isolation) { try host.pressKey(.return) }
        expectFailure(.isolation) { _ = try host.performKeyEquivalent(.return) }
        #expect(control.tag == 0)
        #expect(receiver.calls == 0)
        let local = KeyboardTarget()
        control.addSubview(local)
        control.target = local
        try host.pressKey(.return)
        #expect(control.tag == 2)
        #expect(local.calls == 1)
        #expect(receiver.calls == 0)
        try host.checkIsolation()
        try other.checkIsolation()
    }
}

private final class InertChild: NSView {
    var calls = 0
    override var acceptsFirstResponder: Bool { true }
    override func keyDown(with event: NSEvent) { calls += 1 }
    override func keyUp(with event: NSEvent) { calls += 1 }
    override func accessibilityPerformPress() -> Bool {
        calls += 1
        return true
    }
}

private final class InertStepper: NSStepper {
    override var acceptsFirstResponder: Bool { true }
    override func keyDown(with event: NSEvent) { tag += 1 }
    override func keyUp(with event: NSEvent) { tag += 1 }
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        tag += 1
        return true
    }
}

private final class InertSegments: NSSegmentedControl {
    override var acceptsFirstResponder: Bool { true }
    override func keyDown(with event: NSEvent) { tag += 1 }
    override func keyUp(with event: NSEvent) { tag += 1 }
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        tag += 1
        return true
    }
}

private final class KeyboardTarget: NSView {
    var calls = 0
    @objc func take(_ sender: NSControl) { calls += 1 }
}

private final class KeyControl: NSButton {
    override var acceptsFirstResponder: Bool { true }
    override func keyDown(with event: NSEvent) {
        tag += 1
        sendAction(action, to: target)
    }
    override func keyUp(with event: NSEvent) { tag += 1 }
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        tag += 1
        return sendAction(action, to: target)
    }
}
