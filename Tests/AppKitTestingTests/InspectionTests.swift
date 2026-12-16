import AppKit
import AppKitTesting
import Testing

@MainActor
struct InspectionTests {
    @Test func aFailedIsolationCheckStopsTheClickBeforeItChangesState() throws {
        let button = PresentingButton(checkboxWithTitle: "Share", target: nil, action: nil)
        let host = try AppKitHost(button)
        defer { host.close() }
        let share = try host.byRole(.checkBox).exactlyOne()
        button.present = true
        expectFailure(.isolation) { try share.press() }
        #expect(button.state == .off)
        #expect(button.window?.isVisible == false)
    }

    @Test func aFailedIsolationCheckPreventsAnAXAdjustment() throws {
        let slider = PresentingSlider(value: 5, minValue: 0, maxValue: 10, target: nil, action: nil)
        let host = try AppKitHost(slider)
        defer { host.close() }
        let volume = try host.byRole(.slider).exactlyOne()
        slider.present = true
        expectFailure(.isolation) { try volume.requestAdjustment(.increment) }
        #expect(slider.doubleValue == 5)
        #expect(slider.window?.isVisible == false)
    }

    @Test func deniedRoleSubroleOrEnabledStateCannotEstablishAbsence() async throws {
        let button = RestrictedButton(checkboxWithTitle: "Flag", target: nil, action: nil)
        let host = try AppKitHost(button)
        defer { host.close() }
        let flag = host.byRole(.checkBox, name: "Flag")
        let before = try flag.exactlyOne()
        for selector in [
            #selector(NSAccessibilityProtocol.accessibilityRole),
            #selector(NSAccessibilityProtocol.accessibilitySubrole),
            #selector(NSAccessibilityProtocol.isAccessibilityEnabled),
        ] {
            button.denied = selector
            expectFailure(.unsupported) { try before.press() }
            let failure = await #expect(throws: AppKitTestError.self) {
                try await flag.requireAbsence(for: .zero)
            }
            #expect(failure?.reason == .unsupported)
            #expect(failure?.errorDescription == failure?.description)
            #expect(button.state == .off)
        }
        button.denied = nil
        try flag.exactlyOne().press()
        #expect(button.state == .on)
    }
}

private final class PresentingButton: NSButton {
    var present = false

    override func isAccessibilitySelectorAllowed(_ selector: Selector) -> Bool {
        if present && selector == #selector(NSAccessibilityProtocol.accessibilityPerformPress) {
            window?.orderFront(nil)
        }
        return super.isAccessibilitySelectorAllowed(selector)
    }
}

private final class PresentingSlider: NSSlider {
    var present = false

    override func isAccessibilitySelectorAllowed(_ selector: Selector) -> Bool {
        if present && selector == #selector(NSAccessibilityProtocol.accessibilityPerformIncrement) {
            window?.orderFront(nil)
        }
        return super.isAccessibilitySelectorAllowed(selector)
    }
}

private final class RestrictedButton: NSButton {
    var denied: Selector?

    override func isAccessibilitySelectorAllowed(_ selector: Selector) -> Bool {
        selector != denied && super.isAccessibilitySelectorAllowed(selector)
    }
}

extension InspectionTests {
    @Test func anAccessibilityPressCannotRunAfterAWindowAttempt() throws {
        let view = PresentingView()
        let host = try AppKitHost(view)
        defer { host.close() }
        let send = try host.byRole(.button).exactlyOne()
        view.present = true
        expectFailure(.isolation) { try send.performAccessibilityPress() }
        #expect(view.deliveries == 0)
        #expect(view.window?.isVisible == false)
    }

    @Test func inspectingAFieldMustLeaveTheHostIsolatedBeforeTyping() throws {
        for commit in [false, true] {
            let field = PresentingField(string: "")
            let host = try AppKitHost(field)
            defer { host.close() }
            try host.byRole(.textField).exactlyOne().focusForEditing()
            field.present = true
            if commit {
                expectFailure(.isolation) { try host.insertText("π") }
            } else {
                expectFailure(.isolation) { try host.typePrintableASCII("x") }
            }
            #expect(field.currentEditor()?.string == "")
            #expect(field.window?.isVisible == false)
        }
    }

    @Test func anUnverifiableVirtualParentCannotSilentlyDisappear() throws {
        let root = NSView()
        let proxy = NSAccessibilityElement()
        let parent = NSObject()
        proxy.setAccessibilityParent(parent)
        proxy.setAccessibilityRole(.button)
        root.setAccessibilityChildren([proxy])
        let host = try AppKitHost(root)
        defer { host.close() }
        withExtendedLifetime(parent) {
            _ = expectFailure(.unsupported) { _ = try host.byRole(.button).atMostOne() }
        }
    }
}

private final class PresentingView: NSView {
    var present = false
    var deliveries = 0
    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .button }
    override func isAccessibilityEnabled() -> Bool { true }

    override func isAccessibilitySelectorAllowed(_ selector: Selector) -> Bool {
        if present && selector == #selector(NSAccessibilityProtocol.accessibilityPerformPress) {
            window?.orderFront(nil)
        }
        return super.isAccessibilitySelectorAllowed(selector)
    }

    override func accessibilityPerformPress() -> Bool {
        deliveries += 1
        return true
    }
}

private final class PresentingField: NSTextField {
    var present = false

    override func isAccessibilitySelectorAllowed(_ selector: Selector) -> Bool {
        if present && selector == #selector(NSAccessibilityProtocol.isAccessibilityEnabled) {
            window?.orderFront(nil)
        }
        return super.isAccessibilitySelectorAllowed(selector)
    }
}
