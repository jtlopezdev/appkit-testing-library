import AppKit
import AppKitTesting
import Testing

@MainActor
struct ActionRouteTests {
    @Test func aLateTargetSwapCannotSendToAnotherHostedController() throws {
        let local = ActionReceiver()
        let remote = ActionReceiver()
        let button = ChangingCommand(
            checkboxWithTitle: "Send", target: local, action: #selector(ActionReceiver.receive))
        button.sizeToFit()
        local.addSubview(button)
        let host = try AppKitHost(local)
        let other = try AppKitHost(remote)
        defer {
            host.close()
            other.close()
        }
        let send = try host.getByRole(.checkBox, name: "Send")
        button.duringRevalidation = { button.target = remote }
        expectFailure(.stale) { try send.press(requiringCenterHit: true) }
        #expect(button.target === remote)
        #expect(button.state == .off)
        #expect(local.calls == 0)
        #expect(remote.calls == 0)
        try host.checkIsolation()
        try other.checkIsolation()
    }

    @Test func aControlCannotAcquireASurpriseActionDuringRevalidation() throws {
        let local = ActionReceiver()
        let button = ChangingCommand(checkboxWithTitle: "Send", target: local, action: nil)
        local.addSubview(button)
        let host = try AppKitHost(local)
        defer { host.close() }
        let send = try host.getByRole(.checkBox)
        button.duringRevalidation = { button.action = #selector(ActionReceiver.receive) }
        expectFailure(.stale) { try send.press() }
        #expect(button.action == #selector(ActionReceiver.receive))
        #expect(button.state == .off)
        #expect(local.calls == 0)
        try host.checkIsolation()
    }

    @Test func movingTheOriginalTargetToAnotherWindowStopsDelivery() throws {
        let receiver = ActionReceiver()
        let root = NSView()
        let second = NSView()
        let button = ChangingCommand(
            checkboxWithTitle: "Send", target: receiver, action: #selector(ActionReceiver.receive))
        root.addSubview(button)
        root.addSubview(receiver)
        let first = try AppKitHost(root)
        let other = try AppKitHost(second)
        defer {
            first.close()
            other.close()
        }
        let send = try first.getByRole(.checkBox)
        button.duringRevalidation = { second.addSubview(receiver) }
        expectFailure(.isolation) { try send.press() }
        #expect(receiver.window === second.window)
        #expect(button.state == .off)
        #expect(receiver.calls == 0)
        try first.checkIsolation()
        try other.checkIsolation()
    }

    @Test func anExplicitApplicationTargetIsOutsideTheHost() throws {
        // A harmless test-only selector. Never call an actual application command.
        let button = NSButton(
            checkboxWithTitle: "Send", target: NSApplication.shared,
            action: #selector(NSApplication.appKitTestingCountCommand))
        let slider = NSSlider(
            value: 5, minValue: 0, maxValue: 10, target: NSApplication.shared,
            action: #selector(NSApplication.appKitTestingCountCommand))
        let field = NSTextField(string: "")
        let host = try AppKitHost(NSStackView(views: [button, slider, field]))
        defer { host.close() }
        let input = try host.getByRole(.textField)
        try input.focus()
        field.target = NSApplication.shared
        field.action = #selector(NSApplication.appKitTestingCountCommand)
        defer { field.action = nil }
        for control in [button as NSControl, slider, field] { control.tag = 0 }
        expectFailure(.isolation) { try host.getByRole(.checkBox).press() }
        expectFailure(.isolation) { try host.getByRole(.slider).adjust(.increment) }
        expectFailure(.isolation) { try host.pressKey(.return) }
        #expect(button.tag == 0)
        #expect(slider.tag == 0)
        #expect(field.tag == 0)
        #expect(button.state == .off)
        #expect(slider.doubleValue == 5)
        #expect(try input.hasFocus())
        try host.checkIsolation()
    }
}

private final class ActionReceiver: NSView {
    var calls = 0
    @objc func receive(_ sender: NSControl) { calls += 1 }
}

private final class ChangingCommand: NSButton {
    var duringRevalidation: (() -> Void)?
    private var checkedPress = false

    override func isAccessibilitySelectorAllowed(_ selector: Selector) -> Bool {
        if selector == #selector(NSAccessibilityProtocol.accessibilityPerformPress) {
            checkedPress = true
        } else if checkedPress && selector == #selector(NSAccessibilityProtocol.accessibilityLabel) {
            checkedPress = false
            let change = duringRevalidation
            duringRevalidation = nil
            change?()
        }
        return super.isAccessibilitySelectorAllowed(selector)
    }
}

extension NSApplication {
    @objc fileprivate func appKitTestingCountCommand(_ sender: NSControl) { sender.tag += 1 }
}
extension ActionRouteTests {
    @Test func lateTargetChangesAlsoStopSliderAdjustments() throws {
        let local = ActionReceiver()
        let remote = ActionReceiver()
        let slider = ChangingSlider(
            value: 5, minValue: 0, maxValue: 10, target: local, action: #selector(ActionReceiver.receive))
        local.addSubview(slider)
        let first = try AppKitHost(local)
        let second = try AppKitHost(remote)
        defer {
            first.close()
            second.close()
        }
        let volume = try first.getByRole(.slider)
        slider.duringRevalidation = { slider.target = remote }
        expectFailure(.stale) { try volume.adjust(.increment) }
        #expect(slider.target === remote)
        #expect(slider.doubleValue == 5)
        #expect(local.calls == 0)
        #expect(remote.calls == 0)
        try first.checkIsolation()
        try second.checkIsolation()
    }
}

private final class ChangingSlider: NSSlider {
    var duringRevalidation: (() -> Void)?
    private var checkedAdjustment = false

    override func isAccessibilitySelectorAllowed(_ selector: Selector) -> Bool {
        if selector == #selector(NSAccessibilityProtocol.accessibilityPerformIncrement) {
            checkedAdjustment = true
        } else if checkedAdjustment && selector == #selector(NSAccessibilityProtocol.accessibilityLabel) {
            checkedAdjustment = false
            let change = duringRevalidation
            duringRevalidation = nil
            change?()
        }
        return super.isAccessibilitySelectorAllowed(selector)
    }
}
