import AppKit
import AppKitTesting
import Testing

@MainActor
struct TargetIsolationTests {
    @Test func knownForeignTargetsAreRejectedBeforeClickOrAdjustment() throws {
        let button = NSButton(checkboxWithTitle: "Update", target: nil, action: nil)
        let slider = NSSlider(value: 5, minValue: 0, maxValue: 10, target: nil, action: nil)
        let host = try AppKitHost(NSStackView(views: [button, slider]))
        defer { host.close() }
        let update = try host.getByRole(.checkBox, name: "Update")
        let volume = try host.getByRole(.slider)

        let window = TargetWindow()
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let view = TargetView()
        let controller = TargetController()
        controller.view = view
        window.contentViewController = controller
        let owner = TargetWindowController(window: window)
        let other = try AppKitHost(window: window)
        defer { other.close() }
        try #require(view.window === window)
        try #require(owner.isWindowLoaded)
        for target: NSResponder in [view, controller, owner, window] {
            for control: NSControl in [button, slider] {
                control.target = target
                control.action = #selector(TargetView.receive)
            }
            expectFailure(.isolation) { try update.press() }
            #expect(button.state == .off)
            expectFailure(.isolation) { try volume.adjust(.increment) }
            #expect(slider.doubleValue == 5)
        }
        #expect(controller.calls == 0)
        #expect(owner.calls == 0)
        let local = NSButton(title: "Local", target: controller, action: #selector(TargetController.receive))
        view.addSubview(local)
        try other.getByRole(.button, name: "Local").press()
        #expect(controller.calls == 1)
        try host.checkIsolation()
        try other.checkIsolation()
    }

    @Test func checkingTargetOwnershipDoesNotLoadAViewOrWindow() throws {
        let button = NSButton(title: "Update", target: nil, action: #selector(TargetController.receive))
        let host = try AppKitHost(button)
        defer { host.close() }
        let update = try host.getByRole(.button, name: "Update")
        let controller = TargetController()
        let owner = TargetWindowController(windowNibName: "Unused")
        try #require(!owner.isWindowLoaded)
        button.target = controller
        try update.press()
        #expect(!controller.isViewLoaded)
        #expect(controller.calls == 1)
        button.target = owner
        try update.press()
        #expect(!owner.isWindowLoaded)
        #expect(owner.calls == 1)
    }
}

private final class TargetView: NSView {
    @objc func receive(_ sender: NSControl) { Issue.record("Action reached a foreign view.") }
}

private final class TargetWindow: NSWindow {
    @objc func receive(_ sender: NSControl) { Issue.record("Action reached a foreign window.") }
}

private final class TargetController: NSViewController {
    var calls = 0
    override func loadView() { view = NSView() }
    @objc func receive(_ sender: NSControl) { calls += 1 }
}

private final class TargetWindowController: NSWindowController {
    var calls = 0
    override func loadWindow() { Issue.record("Routing loaded an unrelated window.") }
    @objc func receive(_ sender: NSControl) { calls += 1 }
}

extension TargetIsolationTests {
    @Test func aCellTargetBelongsToItsControlWindow() throws {
        let receiver = TargetCell()
        let owner = NSButton()
        owner.cell = receiver
        let other = try AppKitHost(owner)
        defer { other.close() }
        try #require(receiver.controlView === owner)
        let check = NSButton(
            checkboxWithTitle: "Update", target: receiver, action: #selector(TargetCell.receive))
        let slider = NSSlider(
            value: 5, minValue: 0, maxValue: 10, target: receiver, action: #selector(TargetCell.receive))
        let host = try AppKitHost(NSStackView(views: [check, slider]))
        defer { host.close() }
        expectFailure(.isolation) { try host.getByRole(.checkBox).press() }
        #expect(receiver.calls == 0)
        #expect(check.state == .off)
        expectFailure(.isolation) { try host.getByRole(.slider).adjust(.increment) }
        #expect(receiver.calls == 0)
        #expect(slider.doubleValue == 5)
        try host.checkIsolation()
        try other.checkIsolation()
    }

    @Test func endingAnEditCannotDispatchToAForeignFieldTarget() throws {
        let receiver = TargetController()
        let other = try AppKitHost(receiver)
        defer { other.close() }
        for key in [Key.return, .tab, .shiftTab] {
            let field = NSTextField(string: "")
            field.cell?.sendsActionOnEndEditing = true
            let host = try AppKitHost(NSStackView(views: [field, NSTextField(string: "")]))
            defer { host.close() }
            field.setAccessibilityLabel("Task")
            let task = try host.getByRole(.textField, name: "Task")
            try task.focus()
            try host.typeText("local")
            field.target = receiver
            field.action = #selector(TargetController.receive)
            expectFailure(.isolation) { try host.pressKey(key) }
            #expect(receiver.calls == 0)
            #expect(try task.hasFocus())
            #expect(field.currentEditor()?.string == "local")
            field.target = nil
            field.action = nil
            try host.checkIsolation()
            try other.checkIsolation()
        }
    }

    @Test func immediateSearchEditsCannotReachAnotherWindow() async throws {
        let receiver = TargetController()
        let other = try AppKitHost(receiver)
        defer { other.close() }
        let search = NSSearchField(string: "")
        search.sendsWholeSearchString = false
        search.sendsSearchStringImmediately = true
        let host = try AppKitHost(search)
        defer { host.close() }
        let field = try host.getByRole(.textField)
        try field.focus()
        search.target = receiver
        search.action = #selector(TargetController.receive)
        expectFailure(.isolation) { try host.typeText("a") }
        #expect(receiver.calls == 0)
        #expect(search.currentEditor()?.string == "")
        expectFailure(.isolation) { try host.insertText("ß") }
        #expect(receiver.calls == 0)
        #expect(search.currentEditor()?.string == "")
        #expect(try field.hasFocus())
        // Even an immediate search can dispatch on a later turn.
        try await Task.sleep(for: .milliseconds(100))
        #expect(receiver.calls == 0)
        try host.checkIsolation()
        try other.checkIsolation()
    }
}

private final class TargetCell: NSButtonCell {
    var calls = 0
    @objc func receive(_ sender: NSControl) { calls += 1 }
}

extension TargetIsolationTests {
    @Test func requestingFocusCannotCommitToAForeignWindow() throws {
        let receiver = TargetController()
        let other = try AppKitHost(receiver)
        defer { other.close() }
        let first = NSTextField(string: "")
        first.setAccessibilityLabel("First")
        first.cell?.sendsActionOnEndEditing = true
        let next = NSTextField(string: "")
        next.setAccessibilityLabel("Next")
        let host = try AppKitHost(NSStackView(views: [first, next]))
        defer { host.close() }
        let task = try host.getByRole(.textField, name: "First")
        try task.focus()
        try host.typeText("local")
        first.target = receiver
        first.action = #selector(TargetController.receive)
        expectFailure(.isolation) { try task.focus() }
        #expect(receiver.calls == 0)
        expectFailure(.isolation) { try host.getByRole(.textField, name: "Next").focus() }
        #expect(receiver.calls == 0)
        #expect(try task.hasFocus())
        #expect(first.currentEditor()?.string == "local")
        first.action = nil
        try host.checkIsolation()
        try other.checkIsolation()
    }

    @Test func fieldActionsCanStillTargetACellInTheSameWindow() throws {
        let receiver = TargetCell()
        let owner = NSButton()
        owner.cell = receiver
        let field = NSTextField(string: "")
        field.target = receiver
        field.action = #selector(TargetCell.receive)
        let host = try AppKitHost(NSStackView(views: [owner, field]))
        defer { host.close() }
        try #require(receiver.controlView === owner)
        try host.getByRole(.textField).focus()
        try host.typeText("a")
        try host.insertText("ß")
        #expect(receiver.calls == 0)
        try host.pressKey(.return)
        #expect(receiver.calls == 1)
        #expect(field.stringValue == "aß")
        try host.checkIsolation()
    }
}
