import AppKit
import AppKitTesting
import Testing

@MainActor
struct DeliveryTests {
    @Test func aCoveredCenterMustNotAuthorizeAnActionAfterHitTesting() throws {
        let root = NSView()
        let button = MovingButton(checkboxWithTitle: "Send", target: nil, action: nil)
        button.frame = NSRect(x: 30, y: 20, width: 70, height: 24)
        root.addSubview(button)
        let host = try AppKitHost(root)
        defer { host.close() }
        let send = try host.byRole(.checkBox, name: "Send").exactlyOne()
        try #require(try send.geometry().isCenterHittable)
        let cover = NSView(frame: button.frame)
        button.onHit = { root.addSubview(cover) }
        expectFailure(.notHittable) { try send.press(requiringCenterHit: true) }
        #expect(cover.superview === root)
        #expect(try send.geometry().centerHit == .missed)
        #expect(button.clicks == 0)
        #expect(button.state == .off)
        try host.checkIsolation()
    }

    @Test func movingAnActionOutOfItsGroupDuringHitTestingStopsThePress() throws {
        let root = NSView()
        let group = NSView(frame: NSRect(x: 0, y: 0, width: 200, height: 120))
        group.setAccessibilityElement(true)
        group.setAccessibilityRole(.group)
        group.setAccessibilityLabel("Draft")
        let button = MovingButton(checkboxWithTitle: "Send", target: nil, action: nil)
        button.sizeToFit()
        group.addSubview(button)
        root.addSubview(group)
        let host = try AppKitHost(root)
        defer { host.close() }
        let draft = try host.byRole(.group, name: "Draft").exactlyOne()
        let send = try host.byRole(.checkBox, name: "Send", within: draft).exactlyOne()
        try #require(try send.geometry().isCenterHittable)
        button.onHit = { root.addSubview(button) }
        expectFailure(.stale) { try send.press(requiringCenterHit: true) }
        #expect(button.superview === root)
        #expect(button.clicks == 0)
        #expect(button.state == .off)
        try host.checkIsolation()
    }

    @Test func aPressPermissionCheckCannotDisableItsOwnButtonAndStillFire() throws {
        let view = DisablingView()
        let host = try AppKitHost(view)
        defer { host.close() }
        let button = try host.byRole(.button).exactlyOne()
        view.disableDuringCheck = true
        expectFailure(.disabled) { try button.performAccessibilityPress() }
        #expect(!view.isAccessibilityEnabled())
        #expect(view.deliveries == 0)
        try host.checkIsolation()
    }

    @Test func aSharedEditorCannotTransferPendingInputDuringValidation() throws {
        for commit in [false, true] {
            let first = RedirectingField(string: "")
            first.setAccessibilityLabel("Source")
            let next = NSTextField(string: "")
            next.setAccessibilityLabel("Destination")
            let host = try AppKitHost(NSStackView(views: [first, next]))
            defer { host.close() }
            let source = try host.byRole(.textField, name: "Source").exactlyOne()
            let destination = try host.byRole(.textField, name: "Destination").exactlyOne()
            try source.focusForEditing()
            let editor = try #require(first.currentEditor())
            first.redirect = next
            expectFailure(.noFocus) {
                if commit { try host.insertText("¥") } else { try host.typePrintableASCII("x") }
            }
            #expect(try !source.hasFocusNow())
            #expect(try destination.hasFocusNow())
            #expect(next.currentEditor() === editor)
            #expect(editor.string.isEmpty)
            #expect(first.stringValue.isEmpty)
            try host.checkIsolation()
        }
    }

    @Test func aFieldThatBecomesReadOnlyCannotKeepEditing() throws {
        let field = NSTextField(string: "")
        let host = try AppKitHost(field)
        defer { host.close() }
        let element = try host.byRole(.textField).exactlyOne()
        try element.focusForEditing()
        try host.typePrintableASCII("abc")
        field.isEditable = false
        let editor = try #require(field.currentEditor())
        try #require(field.window?.firstResponder === editor)
        try #require(!field.isEditable)
        expectFailure(.disabled) { try host.typePrintableASCII("z") }
        expectFailure(.disabled) { try host.insertText("Ω") }
        expectFailure(.disabled) { try host.pressKey(.delete) }
        #expect(field.currentEditor()?.string == "abc")
        try host.checkIsolation()
    }

    @Test func aConfiguredFieldActionNeedsAnExplicitLocalTarget() throws {
        let field = NSTextField(string: "")
        let host = try AppKitHost(field)
        defer { host.close() }
        let element = try host.byRole(.textField).exactlyOne()
        try element.focusForEditing()
        field.action = #selector(RedirectingField.receive)
        defer { field.action = nil }
        expectFailure(.unsupported) { try host.typePrintableASCII("x") }
        #expect(field.currentEditor()?.string == "")
        #expect(try element.hasFocusNow())
        try host.checkIsolation()
    }
}

private final class MovingButton: NSButton {
    var onHit: (() -> Void)?
    var clicks = 0

    override func hitTest(_ point: NSPoint) -> NSView? {
        let result = super.hitTest(point)
        let action = onHit
        onHit = nil
        action?()
        return result
    }

    override func performClick(_ sender: Any?) {
        clicks += 1
        super.performClick(sender)
    }
}

private final class DisablingView: NSView {
    var disableDuringCheck = false
    var deliveries = 0
    private var enabled = true
    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .button }
    override func isAccessibilityEnabled() -> Bool { enabled }
    override func isAccessibilitySelectorAllowed(_ selector: Selector) -> Bool {
        if disableDuringCheck && selector == #selector(NSAccessibilityProtocol.accessibilityPerformPress) {
            enabled = false
        }
        return super.isAccessibilitySelectorAllowed(selector)
    }
    override func accessibilityPerformPress() -> Bool {
        deliveries += 1
        return true
    }
}

private final class RedirectingField: NSTextField {
    weak var redirect: NSTextField?
    @objc func receive(_ sender: NSTextField) {}

    override func isAccessibilitySelectorAllowed(_ selector: Selector) -> Bool {
        if let next = redirect, selector == #selector(NSAccessibilityProtocol.isAccessibilityEnabled) {
            redirect = nil
            window?.makeFirstResponder(next)
        }
        return super.isAccessibilitySelectorAllowed(selector)
    }
}

extension DeliveryTests {
    @Test func aControlThatChangesWindowsDuringPermissionChecksCannotReceiveAnAction() throws {
        let root = NSView()
        let other = NSView()
        let button = ReparentingButton(checkboxWithTitle: "Pin", target: nil, action: nil)
        root.addSubview(button)
        let first = try AppKitHost(root)
        let second = try AppKitHost(other)
        defer {
            first.close()
            second.close()
        }
        let pin = try first.byRole(.checkBox, name: "Pin").exactlyOne()
        button.destination = other
        expectFailure(.stale) { try pin.press() }
        #expect(button.window === other.window)
        #expect(button.state == .off)
        try first.checkIsolation()
        try second.checkIsolation()
    }
}

private final class ReparentingButton: NSButton {
    weak var destination: NSView?
    override func isAccessibilitySelectorAllowed(_ selector: Selector) -> Bool {
        if let destination, selector == #selector(NSAccessibilityProtocol.accessibilityPerformPress) {
            self.destination = nil
            destination.addSubview(self)
        }
        return super.isAccessibilitySelectorAllowed(selector)
    }
}

extension DeliveryTests {
    @Test func anEligibilityCheckCannotMakeAReadOnlyFieldLookEditable() throws {
        let first = NSTextField(string: "")
        first.setAccessibilityLabel("First")
        let next = ReadOnlyOnFocus(string: "")
        next.setAccessibilityLabel("Next")
        let host = try AppKitHost(NSStackView(views: [first, next]))
        defer { host.close() }
        let source = try host.byRole(.textField, name: "First").exactlyOne()
        let target = try host.byRole(.textField, name: "Next").exactlyOne()
        try source.focusForEditing()
        try host.typePrintableASCII("draft")
        next.changeOnFocus = true
        // A read-only field changes its exposed role to static text.
        expectFailure(.stale) { try target.focusForEditing() }
        #expect(try source.hasFocusNow())
        #expect(try host.byRole(.staticText, name: "Next").read().isFocused == false)
        #expect(first.currentEditor()?.string == "draft")
        try host.checkIsolation()
    }
}

private final class ReadOnlyOnFocus: NSTextField {
    var changeOnFocus = false
    override var acceptsFirstResponder: Bool {
        let result = super.acceptsFirstResponder
        if changeOnFocus {
            changeOnFocus = false
            isEditable = false
            isSelectable = true
        }
        return result
    }
}
