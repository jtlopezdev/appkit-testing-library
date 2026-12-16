import AppKit
import AppKitTesting
import Testing

@MainActor
struct ActionRouteTests {
    @Test(arguments: [Change.hide, .move, .disable, .revoke, .denyState])
    func aLaterSiblingChangingAnAlreadyInspectedButtonStopsDelivery(_ change: Change) throws {
        let root = ActionReceiver()
        let button = ChangingCommand(
            checkboxWithTitle: "Send", target: root, action: #selector(ActionReceiver.receive))
        button.sizeToFit()
        let status = UpdatingStatus()
        let otherRow = NSView()
        root.addSubview(otherRow)
        root.addSubview(button)
        root.addSubview(status)
        root.setAccessibilityChildren([try #require(button.cell), status])
        let host = try AppKitHost(root)
        defer { host.close() }
        let send = try host.byRole(.checkBox, name: "Send").exactlyOne()
        button.duringRevalidation = {
            status.update = {
                switch change {
                case .hide: button.isHidden = true
                case .move: otherRow.addSubview(button)
                case .disable: button.isEnabled = false
                case .revoke: button.allowPress = false
                case .denyState: button.allowEnabledCheck = false
                }
            }
        }
        expectFailure(change.reason) { try send.press() }
        #expect(button.isHidden == (change == .hide))
        #expect((button.superview === otherRow) == (change == .move))
        #expect(button.isEnabled == (change != .disable))
        #expect(button.allowPress == (change != .revoke))
        #expect(button.allowEnabledCheck == (change != .denyState))
        #expect(button.state == .off)
        #expect(root.calls == 0)
        if change == .denyState {
            expectFailure(.unsupported) { _ = try host.byRole(.checkBox).atMostOne() }
        } else {
            #expect(try (host.byRole(.checkBox).atMostOne() == nil) == (change == .hide))
        }
        try host.checkIsolation()
    }

    enum Change: Sendable {
        case hide, move, disable, revoke, denyState

        var reason: AppKitTestError.Reason {
            switch self {
            case .hide, .move: .stale
            case .disable: .disabled
            case .revoke, .denyState: .unsupported
            }
        }
    }

    @Test func aLaterSiblingMovingAVirtualActionCannotSendToAnotherWindow() throws {
        let root = NSView()
        let foreign = NSView()
        let status = UpdatingStatus()
        let save = PendingAction()
        save.setAccessibilityRole(.button)
        save.setAccessibilityLabel("Save")
        save.setAccessibilityEnabled(true)
        save.setAccessibilityParent(root)
        root.addSubview(status)
        root.setAccessibilityChildren([save, status])
        let first = try AppKitHost(root)
        let other = try AppKitHost(foreign)
        defer {
            first.close()
            other.close()
        }
        let saveButton = try first.byRole(.button, name: "Save").exactlyOne()
        save.onCheck = { status.update = { save.setAccessibilityParent(foreign) } }
        expectFailure(.stale) { try saveButton.performAccessibilityPress() }
        #expect(save.accessibilityParent() as? NSView === foreign)
        #expect(save.calls == 0)
        #expect(try first.byRole(.button).atMostOne() == nil)
        try first.checkIsolation()
        try other.checkIsolation()
    }

    @Test(arguments: [Change.disable, .revoke])
    func aLaterSiblingCanWithdrawAVirtualButtonPress(_ change: Change) throws {
        let root = NSView()
        let status = UpdatingStatus()
        let save = PendingAction()
        save.setAccessibilityRole(.button)
        save.setAccessibilityEnabled(true)
        save.setAccessibilityParent(root)
        root.addSubview(status)
        root.setAccessibilityChildren([save, status])
        let host = try AppKitHost(root)
        defer { host.close() }
        let button = try host.byRole(.button).exactlyOne()
        save.onCheck = {
            status.update = {
                if change == .disable { save.setAccessibilityEnabled(false) }
                if change == .revoke { save.allowPress = false }
            }
        }
        expectFailure(change.reason) { try button.press() }
        #expect(save.isAccessibilityEnabled() == (change != .disable))
        #expect(save.allowPress == (change != .revoke))
        #expect(save.calls == 0)
        try host.checkIsolation()
    }

    @Test(arguments: [false, true])
    func aValueGetterCannotMoveItsOwnOrTheNextFieldOutOfScope(_ moveNext: Bool) throws {
        let root = NSView()
        let destination = NSView()
        let fields = [NSTextField(string: ""), NSTextField(string: "")]
        let cells = [ValueRecordingCell(textCell: "First"), ValueRecordingCell(textCell: "Last")]
        for (field, cell) in zip(fields, cells) {
            field.cell = cell
            field.isEditable = true
            root.addSubview(field)
        }
        root.setAccessibilityChildren(cells)
        let host = try AppKitHost(root)
        let other = try AppKitHost(destination)
        defer {
            host.close()
            other.close()
        }
        let original = try host.byRole(.textField).oneOrMore()
        try #require(original.map(\.atLookup.value) == ["First", "Last"])
        let moving = fields[moveNext ? 1 : 0]
        cells[0].onValue = {
            destination.addSubview(moving)
            moving.stringValue = "foreign"
            cells[1].reads = 0
        }
        expectFailure(.stale) { _ = try host.byRole(.textField).oneOrMore() }
        #expect(moving.window === destination.window)
        #expect(cells[1].reads == 0)
        #expect(try other.byRole(.textField).read().value == "foreign")
        try host.checkIsolation()
        try other.checkIsolation()
    }

    @Test func aLaterSiblingMovingAnEarlierFieldCannotExposeItsForeignValue() throws {
        let first = NSView()
        let second = NSView()
        let field = NSTextField(string: "")
        let cell = ValueRecordingCell(textCell: "local")
        field.cell = cell
        field.isEditable = true
        field.setAccessibilityLabel("Account")
        let status = UpdatingStatus()
        first.addSubview(field)
        first.addSubview(status)
        first.setAccessibilityChildren([cell, status])
        let local = try AppKitHost(first)
        let other = try AppKitHost(second)
        defer {
            local.close()
            other.close()
        }
        #expect(try local.byRole(.textField, name: "Account").read().value == "local")
        status.update = {
            second.addSubview(field)
            field.stringValue = "other"
            cell.reads = 0
        }
        expectFailure(.stale) { _ = try local.byRole(.textField, name: "Account").exactlyOne() }
        #expect(field.window === second.window)
        #expect(cell.reads == 0)
        #expect(try local.byRole(.textField).atMostOne() == nil)
        #expect(try other.byRole(.textField, name: "Account").read().value == "other")
        try local.checkIsolation()
        try other.checkIsolation()
    }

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
        let send = try host.byRole(.checkBox, name: "Send").exactlyOne()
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
        let send = try host.byRole(.checkBox).exactlyOne()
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
        let send = try first.byRole(.checkBox).exactlyOne()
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
        let input = try host.byRole(.textField).exactlyOne()
        try input.focusForEditing()
        field.target = NSApplication.shared
        field.action = #selector(NSApplication.appKitTestingCountCommand)
        defer { field.action = nil }
        for control in [button as NSControl, slider, field] { control.tag = 0 }
        expectFailure(.isolation) { try host.byRole(.checkBox).exactlyOne().press() }
        expectFailure(.isolation) { try host.byRole(.slider).exactlyOne().requestAdjustment(.increment) }
        expectFailure(.isolation) { try host.pressKey(.return) }
        #expect(button.tag == 0)
        #expect(slider.tag == 0)
        #expect(field.tag == 0)
        #expect(button.state == .off)
        #expect(slider.doubleValue == 5)
        #expect(try input.hasFocusNow())
        try host.checkIsolation()
    }
}

private final class UpdatingStatus: NSView {
    var update: (() -> Void)?
    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .staticText }
    override func accessibilityLabel() -> String? {
        let change = update
        update = nil
        change?()
        return "Updated"
    }
}

private final class ValueRecordingCell: NSTextFieldCell {
    var reads = 0
    var onValue: (() -> Void)?
    override func accessibilityValue() -> Any? {
        reads += 1
        let change = onValue
        onValue = nil
        change?()
        return super.accessibilityValue()
    }
}

private final class PendingAction: NSAccessibilityElement {
    var onCheck: (() -> Void)?
    var allowPress = true
    var calls = 0
    override func isAccessibilitySelectorAllowed(_ selector: Selector) -> Bool {
        if selector == #selector(NSAccessibilityProtocol.accessibilityPerformPress) {
            let change = onCheck
            onCheck = nil
            change?()
            if !allowPress { return false }
        }
        return super.isAccessibilitySelectorAllowed(selector)
    }
    override func accessibilityPerformPress() -> Bool {
        calls += 1
        return true
    }
}

private final class ActionReceiver: NSView {
    var calls = 0
    @objc func receive(_ sender: NSControl) { calls += 1 }
}

private final class ChangingCommand: NSButton {
    var duringRevalidation: (() -> Void)?
    var allowPress = true
    var allowEnabledCheck = true
    private var checkedPress = false

    override func isAccessibilitySelectorAllowed(_ selector: Selector) -> Bool {
        if selector == #selector(NSAccessibilityProtocol.isAccessibilityEnabled), !allowEnabledCheck {
            return false
        }
        if selector == #selector(NSAccessibilityProtocol.accessibilityPerformPress) {
            if !allowPress { return false }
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
    @Test func aLaterSiblingCanWithdrawASliderAdjustment() throws {
        let root = ActionReceiver()
        let slider = ChangingSlider(
            value: 5, minValue: 0, maxValue: 10, target: root, action: #selector(ActionReceiver.receive))
        let status = UpdatingStatus()
        root.addSubview(slider)
        root.addSubview(status)
        root.setAccessibilityChildren([try #require(slider.cell), status])
        let host = try AppKitHost(root)
        defer { host.close() }
        let volume = try host.byRole(.slider).exactlyOne()
        slider.duringRevalidation = { status.update = { slider.allowIncrement = false } }
        expectFailure(.unsupported) { try volume.requestAdjustment(.increment) }
        #expect(!slider.allowIncrement)
        #expect(slider.doubleValue == 5)
        #expect(root.calls == 0)
        try host.checkIsolation()
    }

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
        let volume = try first.byRole(.slider).exactlyOne()
        slider.duringRevalidation = { slider.target = remote }
        expectFailure(.stale) { try volume.requestAdjustment(.increment) }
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
    var allowIncrement = true
    private var checkedAdjustment = false

    override func isAccessibilitySelectorAllowed(_ selector: Selector) -> Bool {
        if selector == #selector(NSAccessibilityProtocol.accessibilityPerformIncrement) {
            if !allowIncrement { return false }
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
