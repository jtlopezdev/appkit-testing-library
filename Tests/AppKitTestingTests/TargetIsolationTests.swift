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
