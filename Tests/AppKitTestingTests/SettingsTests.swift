import AppKit
import AppKitTesting
import Testing

@MainActor
struct SettingsTests {
    @Test func theNativeSwitchExposesItsSubroleStateAndOneAction() throws {
        let sink = SettingsTarget()
        let control = NSSwitch()
        control.target = sink
        control.action = #selector(SettingsTarget.changed)
        control.setAccessibilityLabel("Updates")
        let host = try AppKitHost(control)
        defer { host.close() }
        let updates = host.byRole(.button, name: "Updates", subrole: .switch)
        let before = try updates.get()
        #expect(before.checkState == .off)
        try before.press()
        #expect(sink.count == 1)
        #expect(control.state == .on)
        #expect(try updates.get().checkState == .on)
        #expect(try host.snapshot().first?.checkState == .on)
        control.isEnabled = false
        expectFailure(.disabled) { try before.press() }
        #expect(sink.count == 1)
    }

    @Test func anAXAdjustmentDeliversOneNativeChangeAndExposesTheActualValue() throws {
        let sink = SettingsTarget()
        let stepper = NSStepper()
        stepper.setAccessibilityLabel("Copies")
        stepper.minValue = 0
        stepper.maxValue = 10
        stepper.increment = 1
        stepper.integerValue = 5
        stepper.target = sink
        stepper.action = #selector(SettingsTarget.changed)
        let slider = NSSlider(
            value: 5, minValue: 0, maxValue: 10, target: sink, action: #selector(SettingsTarget.changed))
        slider.setAccessibilityLabel("Volume")
        let host = try AppKitHost(NSStackView(views: [stepper, slider]))
        defer { host.close() }
        let copies = host.byRole(.incrementor, name: "Copies")
        try copies.get().adjust(.increment)
        #expect(sink.count == 1)
        #expect(try copies.get().value == "6")
        #expect(stepper.integerValue == 6)
        try copies.get().adjust(.decrement)
        #expect(sink.count == 2)
        #expect(try copies.get().value == "5")
        let volume = host.byRole(.slider, name: "Volume")
        let before = try volume.get()
        let initial = try #require(before.value.flatMap(Double.init))
        #expect(initial == slider.doubleValue)
        try before.adjust(.increment)
        #expect(sink.count == 3)
        #expect(slider.doubleValue > 5)
        let changed = try #require(volume.get().value.flatMap(Double.init))
        #expect(changed == slider.doubleValue)
        #expect(changed > initial)
        try before.adjust(.decrement)
        #expect(sink.count == 4)
        #expect(slider.doubleValue == 5)
        #expect(try volume.get().value.flatMap(Double.init) == initial)
        slider.isEnabled = false
        expectFailure(.disabled) { try before.adjust(.increment) }
        #expect(sink.count == 4)
    }

    @Test func aDeniedOrImplicitAdjustmentCannotDispatch() throws {
        let sink = SettingsTarget()
        let slider = ProtectedSlider()
        slider.minValue = 1
        slider.maxValue = 9
        slider.doubleValue = 5
        slider.action = #selector(SettingsTarget.changed)
        let host = try AppKitHost(slider)
        defer { host.close() }
        let item = try host.getByRole(.slider)
        expectFailure(.unsupported) { try item.adjust(.increment) }
        slider.target = sink
        expectFailure(.unsupported) { try item.adjust(.decrement) }
        #expect(sink.count == 0)
        #expect(slider.doubleValue == 5)
    }

    @Test func segmentsExposeStateButCannotStopTheRunnerWithAPress() throws {
        let sink = SettingsTarget()
        let control = NSSegmentedControl(
            labels: ["Light", "Dark"], trackingMode: .selectOne,
            target: sink, action: #selector(SettingsTarget.changed))
        control.setAccessibilityLabel("Appearance")
        control.selectedSegment = 0
        let host = try AppKitHost(control)
        defer { host.close() }
        let group = try host.getByRole(.radioGroup, name: "Appearance")
        let dark = host.byRole(.radioButton, name: "Dark", within: group)
        let part = try dark.get()
        #expect(part.checkState == .off)
        let guidance = expectFailure(.unsupported) { try part.press() }
        #expect(guidance.contains("visible"))
        expectFailure(.unsupported) { try part.performAccessibilityPress() }
        #expect(sink.count == 0)
        #expect(control.selectedSegment == 0)

        // Change the fixture to check a fresh read, never as an activation.
        control.selectedSegment = 1
        #expect(try dark.get().checkState == .on)
        #expect(part.checkState == .off)
    }

    @Test func noSegmentProxyCanBypassTheReadOnlyBoundary() throws {
        let control = NSSegmentedControl(labels: ["A"], trackingMode: .momentary, target: nil, action: nil)
        let root = NSView()
        root.addSubview(control)
        let host = try AppKitHost(root)
        defer { host.close() }
        let cell = try #require(control.cell)
        let element = CountingSegment()
        element.setAccessibilityLabel("A")
        element.setAccessibilityEnabled(true)
        root.setAccessibilityChildren([element])
        for owner: AnyObject in [control, cell] {
            element.setAccessibilityParent(owner)
            for role in [NSAccessibility.Role.button, .checkBox, .radioButton] {
                element.setAccessibilityRole(role)
                let part = try host.getByRole(role, name: "A")
                expectFailure(.unsupported) { try part.press() }
                expectFailure(.unsupported) { try part.performAccessibilityPress() }
                #expect(element.attempts == 0)
            }
        }
    }

    @Test func aRefusingSliderReportsItsAnswerWithoutFallbackOrRetry() throws {
        let slider = NSSlider()
        let cell = RefusingSliderCell()
        slider.cell = cell
        let host = try AppKitHost(slider)
        defer { host.close() }
        let result = try host.getByRole(.slider).adjust(.increment)
        #expect(!result)
        #expect(cell.attempts == 1)
    }

    @Test func comboAndTabProxiesDoNotPoisonOtherControlsOrClaimCompleteness() throws {
        let root = NSView()
        let combo = NSComboBox()
        combo.setAccessibilityLabel("Server")
        let tabs = NSTabView()
        tabs.setAccessibilityLabel("Sections")
        let first = NSTabViewItem(identifier: "general")
        first.label = "General"
        first.view = NSTextField(labelWithString: "Welcome")
        tabs.addTabViewItem(first)
        let button = NSButton(title: "Save", target: nil, action: nil)
        for item in [button, tabs, combo] { root.addSubview(item) }
        let host = try AppKitHost(root)
        defer { host.close() }
        _ = try host.getByRole(.button, name: "Save")
        _ = try host.getByRole(.comboBox, name: "Server")
        _ = try host.getByRole(.tabGroup, name: "Sections")
        if try host.snapshot().contains(where: { $0.omittedChildren > 0 }) {
            expectFailure(.unsupported) { try host.requireCompleteTree() }
        }
    }
}

private final class CountingSegment: NSAccessibilityElement {
    var attempts = 0
    override func accessibilityPerformPress() -> Bool {
        attempts += 1
        return true
    }
}

private final class RefusingSliderCell: NSSliderCell {
    var attempts = 0
    override func accessibilityPerformIncrement() -> Bool {
        attempts += 1
        return false
    }
}

private final class ProtectedSlider: NSSlider {
    override func isAccessibilitySelectorAllowed(_ selector: Selector) -> Bool {
        selector != #selector(NSAccessibilityProtocol.accessibilityPerformDecrement)
            && super.isAccessibilitySelectorAllowed(selector)
    }
}

@MainActor
private final class SettingsTarget: NSObject {
    var count = 0
    @objc func changed(_ sender: Any?) { count += 1 }
}
