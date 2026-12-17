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
        let before = try updates.exactlyOne()
        #expect(before.atLookup.checkState == .off)
        try before.press()
        #expect(sink.count == 1)
        #expect(control.state == .on)
        #expect(try updates.read().checkState == .on)
        #expect(try host.snapshot().first?.checkState == .on)
        control.isEnabled = false
        expectFailure(.disabled) { try before.press() }
        #expect(sink.count == 1)
    }

    @Test func steppersAreReadableButCannotInterruptTheTestRunner() async throws {
        let sink = SettingsTarget()
        let stepper = NSStepper()
        stepper.setAccessibilityLabel("Copies")
        stepper.minValue = 0
        stepper.maxValue = 10
        stepper.increment = 1
        stepper.integerValue = 5
        stepper.target = sink
        stepper.action = #selector(SettingsTarget.changed)
        let host = try AppKitHost(stepper)
        defer { host.close() }
        let copies = host.byRole(.incrementor, name: "Copies")
        #expect(try copies.read().value == "5")
        for direction in Element.Adjustment.allCases {
            let failure = expectFailure(.unsupported) { try copies.exactlyOne().requestAdjustment(direction) }
            #expect(failure.contains("visible"))
            #expect(sink.count == 0)
            #expect(stepper.integerValue == 5)
            try await Task.sleep(for: .milliseconds(10))
            #expect(try copies.read().value == "5")
        }
    }

    @Test func stepperArrowsCannotBypassTheReadOnlyBoundary() throws {
        let stepper = NSStepper()
        stepper.integerValue = 5
        let host = try AppKitHost(stepper)
        defer { host.close() }
        let arrows = try host.byRole(.button).oneOrMore()
        for arrow in arrows {
            expectFailure(.unsupported) { try arrow.press() }
            expectFailure(.unsupported) { try arrow.performAccessibilityPress() }
            #expect(stepper.integerValue == 5)
        }
    }

    @Test func anAXAdjustmentDeliversOneNativeChangeAndExposesTheActualValue() throws {
        let sink = SettingsTarget()
        let slider = NSSlider(
            value: 5, minValue: 0, maxValue: 10, target: sink, action: #selector(SettingsTarget.changed))
        slider.setAccessibilityLabel("Volume")
        let host = try AppKitHost(slider)
        defer { host.close() }
        let volume = host.byRole(.slider, name: "Volume")
        let before = try volume.exactlyOne()
        let initial = try #require(before.atLookup.value.flatMap(Double.init))
        #expect(initial == slider.doubleValue)
        try before.requestAdjustment(.increment)
        #expect(sink.count == 1)
        #expect(slider.doubleValue > 5)
        let changed = try #require(volume.read().value.flatMap(Double.init))
        #expect(changed == slider.doubleValue)
        #expect(changed > initial)
        try before.requestAdjustment(.decrement)
        #expect(sink.count == 2)
        #expect(slider.doubleValue == 5)
        #expect(try volume.read().value.flatMap(Double.init) == initial)
        slider.isEnabled = false
        expectFailure(.disabled) { try before.requestAdjustment(.increment) }
        #expect(sink.count == 2)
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
        let item = try host.byRole(.slider).exactlyOne()
        expectFailure(.unsupported) { try item.requestAdjustment(.increment) }
        slider.target = sink
        expectFailure(.unsupported) { try item.requestAdjustment(.decrement) }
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
        let group = try host.byRole(.radioGroup, name: "Appearance").exactlyOne()
        let dark = host.byRole(.radioButton, name: "Dark", within: group)
        let part = try dark.exactlyOne()
        #expect(part.atLookup.checkState == .off)
        let guidance = expectFailure(.unsupported) { try part.press() }
        #expect(guidance.contains("visible"))
        expectFailure(.unsupported) { try part.performAccessibilityPress() }
        #expect(sink.count == 0)
        #expect(control.selectedSegment == 0)

        // Change the fixture to check a fresh read, never as an activation.
        control.selectedSegment = 1
        #expect(try dark.read().checkState == .on)
        #expect(part.atLookup.checkState == .off)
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
                let part = try host.byRole(role, name: "A").exactlyOne()
                expectFailure(.unsupported) { try part.press() }
                expectFailure(.unsupported) { try part.performAccessibilityPress() }
                #expect(element.attempts == 0)
            }
        }
    }

    @Test func nestedProxiesCannotBypassTheGuardByChangingParents() throws {
        let root = NSView()
        let control = NSSegmentedControl(labels: ["A"], trackingMode: .momentary, target: nil, action: nil)
        root.addSubview(control)
        let host = try AppKitHost(root)
        defer { host.close() }
        let stepper = NSStepper()
        root.addSubview(stepper)
        let group = NSAccessibilityElement()
        group.setAccessibilityRole(.group)
        group.setAccessibilityParent(root)
        let proxy = CountingSegment()
        proxy.setAccessibilityParent(group)
        proxy.setAccessibilityRole(.button)
        proxy.setAccessibilityEnabled(true)
        root.setAccessibilityChildren([proxy])
        let before = try host.byRole(.button).exactlyOne()
        let cell = try #require(control.cell)
        let stepperCell = try #require(stepper.cell)
        for owner: AnyObject in [control, cell, stepper, stepperCell] {
            group.setAccessibilityParent(owner)
            expectFailure(.unsupported) { try before.press() }
            let during = try host.byRole(.button).exactlyOne()
            group.setAccessibilityParent(root)
            expectFailure(.unsupported) { try during.performAccessibilityPress() }
            #expect(proxy.attempts == 0)
        }
    }

    @Test(arguments: [Exposure.only, .directFirst, .restrictedFirst, .cycle], [false, true])
    func aVirtualActionListedUnderAStepperStaysReadOnly(_ exposure: Exposure, anchored: Bool) throws {
        let root = NSView()
        let stepper = ReportingStepper()
        stepper.integerValue = 5
        root.addSubview(stepper)
        // This inert test double only counts calls. Its parent link tells
        // us nothing about the stepper that later lists it as a child.
        let action = CountingSegment()
        action.setAccessibilityRole(.button)
        action.setAccessibilityLabel("Virtual action")
        action.setAccessibilityEnabled(true)
        let group = NSAccessibilityElement()
        group.setAccessibilityRole(.group)
        group.setAccessibilityChildren([action])
        action.setAccessibilityParent(group)
        group.setAccessibilityParent(anchored ? root : nil)
        root.setAccessibilityChildren([group])
        let host = try AppKitHost(root)
        defer { host.close() }
        let query = host.byRole(.button, name: "Virtual action")
        let ordinary = try query.exactlyOne()
        stepper.list = [group]
        switch exposure {
        case .only: root.setAccessibilityChildren([stepper])
        case .directFirst: root.setAccessibilityChildren([group, stepper])
        case .restrictedFirst: root.setAccessibilityChildren([stepper, group])
        case .cycle:
            // A list shared with an ancestor must terminate without
            // letting the action escape its read-only owner.
            stepper.list = [stepper, group]
            root.setAccessibilityChildren([stepper])
        }
        defer { stepper.list = [] }
        let restricted = try query.exactlyOne()
        for item in [ordinary, restricted] {
            let reason = expectFailure(.unsupported) { try item.performAccessibilityPress() }
            #expect(reason.contains("stepper"))
        }
        root.setAccessibilityChildren([group])
        stepper.list = []
        expectFailure(.unsupported) { try restricted.performAccessibilityPress() }
        #expect(action.attempts == 0)
        #expect(stepper.integerValue == 5)
        if !anchored {
            let reason = expectFailure(.unsupported) { try query.exactlyOne().performAccessibilityPress() }
            #expect(reason.contains("native parent"))
            #expect(action.attempts == 0)
            group.setAccessibilityParent(root)
        }
        // A fresh lookup through just the verified ordinary group remains usable.
        try query.exactlyOne().performAccessibilityPress()
        #expect(action.attempts == 1)
        try host.checkIsolation()
    }

    @Test func aReadOnlyListThroughAnIgnoredViewDoesNotRestrictItsSibling() throws {
        for control: NSControl in [
            NSSegmentedControl(labels: ["One"], trackingMode: .momentary, target: nil, action: nil),
            NSPopUpButton(frame: .zero, pullsDown: false),
        ] {
            let root = NSView()
            let ignored = NSView()
            let proxy = CountingSegment()
            proxy.setAccessibilityRole(.button)
            proxy.setAccessibilityLabel("Virtual action")
            proxy.setAccessibilityEnabled(true)
            ignored.setAccessibilityElement(false)
            ignored.setAccessibilityChildren([proxy])
            control.addSubview(ignored)
            root.addSubview(control)
            let ordinary = NSButton(checkboxWithTitle: "Notify", target: nil, action: nil)
            root.addSubview(ordinary)
            root.setAccessibilityChildren([ignored, try #require(ordinary.cell)])
            let host = try AppKitHost(root)
            defer { host.close() }
            let action = try host.byRole(.button, name: "Virtual action").exactlyOne()
            expectFailure(.unsupported) { try action.performAccessibilityPress() }
            #expect(proxy.attempts == 0)
            try host.byRole(.checkBox, name: "Notify").exactlyOne().press()
            #expect(ordinary.state == .on)
            try host.checkIsolation()
        }
    }

    enum Exposure: Sendable { case only, directFirst, restrictedFirst, cycle }

    @Test func aRefusingSliderReportsItsAnswerWithoutFallbackOrRetry() throws {
        let slider = NSSlider()
        let cell = RefusingSliderCell()
        slider.cell = cell
        let host = try AppKitHost(slider)
        defer { host.close() }
        let handle = try host.byRole(.slider).exactlyOne()
        let response = try handle.requestAdjustment(.increment)
        #expect(!response.appKitReportedSuccess)
        #expect(cell.attempts == 1)
    }

    @Test func comboAndTabProxiesDoNotPoisonOtherControlsOrClaimCompleteness() throws {
        let root = NSView()
        let combo = NSComboBox(frame: NSRect(x: 20, y: 280, width: 240, height: 30))
        combo.setAccessibilityLabel("Server")
        let tabs = NSTabView(frame: NSRect(x: 20, y: 72, width: 400, height: 180))
        tabs.setAccessibilityLabel("Sections")
        let first = NSTabViewItem(identifier: "general")
        first.label = "General"
        first.view = NSTextField(labelWithString: "Welcome")
        tabs.addTabViewItem(first)
        let button = NSButton(title: "Save", target: nil, action: nil)
        button.frame = NSRect(x: 20, y: 18, width: 112, height: 34)
        for item in [button, tabs, combo] { root.addSubview(item) }
        let host = try AppKitHost(root)
        defer { host.close() }
        _ = try host.byRole(.button, name: "Save").exactlyOne()
        for control in [button, tabs, combo] {
            #expect(!control.frame.isEmpty && root.bounds.contains(control.frame))
        }
        #expect(!tabs.contentRect.isEmpty)
        _ = try host.byRole(.comboBox, name: "Server").exactlyOne()
        _ = try host.byRole(.tabGroup, name: "Sections").exactlyOne()
        if try host.snapshot().contains(where: { $0.omittedChildren > 0 }) {
            expectFailure(.unsupported) { try host.requireCompleteTree() }
        }
    }
}

private final class ReportingStepper: NSStepper {
    var list: [Any] = []
    override func accessibilityChildren() -> [Any]? { list }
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
