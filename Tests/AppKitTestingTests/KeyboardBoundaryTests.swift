import AppKit
import AppKitTesting
import Testing

@MainActor
struct KeyboardBoundaryTests {
    @Test func returnModifiersBelongToTheDeliveredEvent() throws {
        let editor = ModifierProbe(frame: .zero)
        editor.setAccessibilityLabel("Document")
        let host = try AppKitHost(editor)
        defer { host.close() }
        let document = try host.byRole(.textArea, name: "Document").exactlyOne()
        try document.focus()
        try host.pressKey(.return)
        try host.pressKey(.return, modifiers: .shift)
        #expect(editor.shiftFlags == [false, true])
        #expect(editor.currentEventMatches == [false, false])
        #expect(try document.isFocused)
        try host.checkIsolation()
    }

    private final class ModifierProbe: NSTextView {
        var shiftFlags: [Bool] = []
        var currentEventMatches: [Bool] = []

        override func keyDown(with event: NSEvent) {
            shiftFlags.append(event.modifierFlags.contains(.shift))
            currentEventMatches.append(NSApp.currentEvent === event)
        }
    }

    @Test func aFocusedPopUpButtonCannotStartTrackingFromTheKeyboard() throws {
        let popup = InertPopUpButton(frame: NSRect(x: 0, y: 0, width: 200, height: 30), pullsDown: false)
        popup.addItems(withTitles: ["Draft", "Review"])
        let host = try AppKitHost(popup)
        defer { host.close() }
        try #require(popup.window?.makeFirstResponder(popup) == true)
        try #require(popup.window?.firstResponder === popup)
        expectFailure(.unsupported) { try host.typePrintableASCII(" ") }
        expectFailure(.unsupported) { try host.pressKey(.downArrow) }
        expectFailure(.unsupported) { _ = try host.performKeyEquivalent(.return) }
        #expect(popup.events == 0)
        #expect(popup.indexOfSelectedItem == 0)
        try host.checkIsolation()
    }

    @Test func aForwardedKeyCannotReachANativeMenuControl() throws {
        let root = NSView()
        let source = ForwardingView()
        let popup = InertPopUpButton(frame: .zero, pullsDown: true)
        let combo = InertComboBox()
        for view in [source, popup, combo] as [NSView] { root.addSubview(view) }
        let host = try AppKitHost(root)
        defer { host.close() }
        try #require(source.window?.makeFirstResponder(source) == true)
        let original = source.nextResponder
        defer { source.nextResponder = original }
        source.nextResponder = popup
        expectFailure(.unsupported) { try host.typePrintableASCII(" ") }
        #expect(popup.events == 0)
        source.nextResponder = combo
        expectFailure(.unsupported) { try host.pressKey(.downArrow) }
        #expect(combo.events == 0)
        try host.pressKey(.downArrow, modifiers: .shift)
        #expect(combo.events == 2)
        #expect(source.window?.firstResponder === source)
        try host.checkIsolation()
    }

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
        let item = try host.byRole(.button).exactlyOne()
        expectFailure(.unsupported) { try item.performAccessibilityPress() }
        try #require(child.window?.makeFirstResponder(child) == true)
        expectFailure(.unsupported) { try host.pressKey(.return) }
        #expect(child.calls == 0)
        try host.checkIsolation()
    }

    @Test func descendantsOfAPopUpButtonCannotBeActivatedLocally() throws {
        let root = NSView()
        let popup = InertPopUpButton(frame: .zero, pullsDown: false)
        let child = InertChild()
        child.setAccessibilityElement(true)
        child.setAccessibilityRole(.button)
        child.setAccessibilityEnabled(true)
        root.addSubview(popup)
        popup.addSubview(child)
        root.setAccessibilityChildren([child])
        let host = try AppKitHost(root)
        defer { host.close() }
        let button = try host.byRole(.button).exactlyOne()
        expectFailure(.unsupported) { try button.performAccessibilityPress() }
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
            expectFailure(.unsupported) { try host.typePrintableASCII(" ") }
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
        expectFailure(.noFocus) { try host.typePrintableASCII("x") }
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

// Count deliveries without invoking the native code that presents menus.
private final class InertPopUpButton: NSPopUpButton {
    var events = 0
    override var acceptsFirstResponder: Bool { true }
    override func keyDown(with event: NSEvent) { events += 1 }
    override func keyUp(with event: NSEvent) { events += 1 }
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        events += 1
        return true
    }
}

private final class InertComboBox: NSComboBox {
    var events = 0
    override func keyDown(with event: NSEvent) { events += 1 }
    override func keyUp(with event: NSEvent) { events += 1 }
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
    var onCheck: (() -> Void)?
    nonisolated override func responds(to selector: Selector!) -> Bool {
        if selector == #selector(take) {
            MainActor.assumeIsolated {
                let change = onCheck
                onCheck = nil
                change?()
            }
        }
        return super.responds(to: selector)
    }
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

extension KeyboardBoundaryTests {
    @Test func inheritedKeyboardForwardingCannotReachAnotherWindow() throws {
        let root = NSView()
        let source = ForwardingView()
        let local = InertChild()
        let remote = InertChild()
        root.addSubview(source)
        root.addSubview(local)
        let host = try AppKitHost(root)
        let other = try AppKitHost(remote)
        defer {
            host.close()
            other.close()
        }
        try #require(source.window?.makeFirstResponder(source) == true)
        let original = source.nextResponder
        defer { source.nextResponder = original }
        source.nextResponder = local
        try host.typePrintableASCII("a")
        #expect(local.calls == 2)
        source.nextResponder = remote
        expectFailure(.isolation) { try host.typePrintableASCII("b") }
        expectFailure(.isolation) { try host.pressKey(.return) }
        #expect(local.calls == 2)
        #expect(remote.calls == 0)
        #expect(source.window?.firstResponder === source)
        try host.checkIsolation()
        try other.checkIsolation()
    }
}

private final class ForwardingView: NSView {
    override var acceptsFirstResponder: Bool { true }
}

extension KeyboardBoundaryTests {
    @Test func aChangedRouteStopsKeyUpAndTheRestOfTheString() throws {
        let source = ReleaseRedirect()
        let foreign = InertChild()
        let host = try AppKitHost(source)
        let other = try AppKitHost(foreign)
        defer {
            host.close()
            other.close()
        }
        try #require(source.window?.makeFirstResponder(source) == true)
        let original = source.nextResponder
        defer { source.nextResponder = original }
        source.redirect = foreign
        expectFailure(.isolation) { try host.typePrintableASCII("xy") }
        #expect(source.received == ["x"])
        #expect(foreign.calls == 0)
        try host.checkIsolation()
        try other.checkIsolation()
    }

    @Test func responderChainsAreCheckedThroughControllersAndReadOnlyOwners() throws {
        let root = NSView()
        let source = InertChild()
        let stepper = InertStepper()
        let child = InertChild()
        root.addSubview(source)
        root.addSubview(stepper)
        stepper.addSubview(child)
        let host = try AppKitHost(root)
        let owner = NSViewController()
        owner.view = NSView()
        let other = try AppKitHost(owner)
        defer {
            host.close()
            other.close()
        }
        try #require(source.window?.makeFirstResponder(source) == true)
        let original = source.nextResponder
        let proxy = NSResponder()
        defer { source.nextResponder = original }
        source.nextResponder = proxy
        proxy.nextResponder = owner
        expectFailure(.isolation) { try host.pressKey(.leftArrow) }
        proxy.nextResponder = NSApplication.shared
        expectFailure(.isolation) { try host.typePrintableASCII("x") }
        proxy.nextResponder = child
        expectFailure(.unsupported) { try host.pressKey(.downArrow) }
        #expect(source.calls == 0)
        #expect(child.calls == 0)
        try host.checkIsolation()
        try other.checkIsolation()
    }
}

private final class ReleaseRedirect: NSView {
    weak var redirect: NSResponder?
    var received: [String] = []
    override var acceptsFirstResponder: Bool { true }
    override func keyDown(with event: NSEvent) {
        received.append(event.characters ?? "")
        nextResponder = redirect
    }
}

extension KeyboardBoundaryTests {
    @Test func anIntermediateControlCannotForwardAnActionToAnotherWindow() throws {
        let root = NSView()
        let source = ForwardingView()
        let relay = KeyControl()
        let destination = KeyboardTarget()
        root.addSubview(source)
        root.addSubview(relay)
        let host = try AppKitHost(root)
        let other = try AppKitHost(destination)
        defer {
            host.close()
            other.close()
        }
        try #require(source.window?.makeFirstResponder(source) == true)
        let original = source.nextResponder
        defer { source.nextResponder = original }
        source.nextResponder = relay
        relay.tag = 0
        relay.target = destination
        relay.action = #selector(KeyboardTarget.take)
        expectFailure(.isolation) { try host.pressKey(.return) }
        #expect(relay.tag == 0)
        #expect(destination.calls == 0)
        try host.checkIsolation()
        try other.checkIsolation()
    }

    @Test func reroutingAnEarlierResponderDuringValidationStopsTheFirstKey() throws {
        let root = NSView()
        let source = ForwardingView()
        let relay = KeyControl()
        let destination = KeyboardTarget()
        let remote = InertChild()
        for view in [source, relay, destination] as [NSView] { root.addSubview(view) }
        let host = try AppKitHost(root)
        let other = try AppKitHost(remote)
        defer {
            host.close()
            other.close()
        }
        try #require(source.window?.makeFirstResponder(source) == true)
        let original = source.nextResponder
        defer { source.nextResponder = original }
        source.nextResponder = relay
        relay.tag = 0
        relay.target = destination
        relay.action = #selector(KeyboardTarget.take)
        destination.onCheck = { source.nextResponder = remote }
        expectFailure(.stale) { try host.typePrintableASCII("x") }
        #expect(source.nextResponder === remote)
        #expect(remote.calls == 0)
        #expect(relay.tag == 0)
        #expect(destination.calls == 0)
        try host.checkIsolation()
        try other.checkIsolation()
    }

    @Test func aCycleInTheKeyboardRouteCannotReachTheFocusedHandler() throws {
        // This handler consumes the event and cannot enter the forwarding loop.
        let source = InertChild()
        let host = try AppKitHost(source)
        defer { host.close() }
        try #require(source.window?.makeFirstResponder(source) == true)
        let original = source.nextResponder
        let intermediate = NSResponder()
        defer {
            intermediate.nextResponder = nil
            source.nextResponder = original
        }
        source.nextResponder = intermediate
        intermediate.nextResponder = source
        expectFailure(.unsupported) { try host.typePrintableASCII("x") }
        #expect(source.calls == 0)
        try host.checkIsolation()
    }

    @Test func inspectingAnAncestorCannotRedirectTheFocusedControlsTarget() throws {
        let root = NSView()
        let source = KeyControl()
        let relay = KeyControl()
        let local = KeyboardTarget()
        let ancestor = KeyboardTarget()
        let remote = KeyboardTarget()
        for view in [source, relay, local, ancestor] as [NSView] { root.addSubview(view) }
        let host = try AppKitHost(root)
        let other = try AppKitHost(remote)
        defer {
            host.close()
            other.close()
        }
        try #require(source.window?.makeFirstResponder(source) == true)
        let original = source.nextResponder
        defer { source.nextResponder = original }
        source.nextResponder = relay
        source.tag = 0
        source.target = local
        source.action = #selector(KeyboardTarget.take)
        relay.target = ancestor
        relay.action = #selector(KeyboardTarget.take)
        ancestor.onCheck = { source.target = remote }
        expectFailure(.stale) { try host.pressKey(.return) }
        #expect(source.target === remote)
        #expect(source.tag == 0)
        #expect(remote.calls == 0)
        #expect(local.calls == 0)
        try host.checkIsolation()
        try other.checkIsolation()
    }
}
