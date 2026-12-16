import AppKit
import AppKitTesting
import Testing

@MainActor
struct InputValidationTests {
    @Test func validatingTheTargetCanDisableAnActiveField() throws {
        enum Input: CaseIterable { case typing, commit, submit, shortcut }
        for operation in Input.allCases {
            let receiver = ValidatingReceiver()
            let field = ValidatedField(string: "")
            field.setAccessibilityLabel("Name")
            field.target = receiver
            field.action = #selector(ValidatingReceiver.receive)
            let host = try AppKitHost(field)
            defer { host.close() }
            let name = try host.byRole(.textField, name: "Name").exactlyOne()
            try name.focusForEditing()
            try host.typePrintableASCII("a")
            let editor = try #require(field.currentEditor())
            receiver.duringCheck = { field.available = false }
            expectFailure(.disabled) {
                switch operation {
                case .typing: try host.typePrintableASCII("b")
                case .commit: try host.insertText("è")
                case .submit: try host.pressKey(.return)
                case .shortcut: _ = try host.performKeyEquivalent(.leftArrow)
                }
            }
            #expect(!field.available)
            #expect(receiver.calls == 0)
            #expect(try name.hasFocusNow())
            #expect(field.currentEditor() === editor)
            #expect(editor.string == "a")
            try host.checkIsolation()
        }
    }

    @Test(arguments: [true, false])
    func changingTheFocusDestinationMustNotCommitTheOldEdit(covered: Bool) throws {
        let receiver = ValidatingReceiver()
        let (root, group, first, next) = makeFields()
        first.cell?.sendsActionOnEndEditing = true
        first.target = receiver
        first.action = #selector(ValidatingReceiver.receive)
        let host = try AppKitHost(root)
        defer { host.close() }
        let name = try host.byRole(.textField, name: "Name").exactlyOne()
        let invoice = try host.byRole(.group, name: "Invoice").exactlyOne()
        let memo = try host.byRole(.textField, name: "Memo", within: invoice).exactlyOne()
        try name.focusForEditing()
        try host.typePrintableASCII("Ana")
        let editor = try #require(first.currentEditor())
        try #require(try memo.geometry().isCenterHittable)
        receiver.duringCheck = {
            if covered { group.addSubview(NSView(frame: next.frame)) } else { root.addSubview(next) }
        }
        expectFailure(covered ? .notHittable : .stale) {
            try memo.focusForEditing(requiringCenterHit: covered)
        }
        if covered {
            #expect(try !memo.geometry().isCenterHittable)
        } else {
            #expect(next.superview === root)
        }
        #expect(receiver.calls == 0)
        #expect(try name.hasFocusNow())
        #expect(first.currentEditor() === editor)
        #expect(editor.string == "Ana")
        #expect(next.currentEditor() == nil)
        try host.checkIsolation()
    }

    @Test func aTargetCannotRevokePermissionAndStillReceiveThePress() throws {
        let receiver = ValidatingReceiver()
        let button = PermissionButton(
            checkboxWithTitle: "Pin", target: receiver, action: #selector(ValidatingReceiver.receive))
        let host = try AppKitHost(button)
        defer { host.close() }
        let pin = try host.byRole(.checkBox, name: "Pin").exactlyOne()
        receiver.duringCheck = { button.allowPress = false }
        expectFailure(.unsupported) { try pin.press() }
        #expect(!button.allowPress)
        #expect(receiver.calls == 0)
        #expect(button.state == .off)
        try host.checkIsolation()
    }

    @Test func aSliderCanLoseAdjustmentPermissionDuringTargetValidation() throws {
        let receiver = ValidatingReceiver()
        let slider = PermissionSlider(
            value: 5, minValue: 0, maxValue: 10, target: receiver,
            action: #selector(ValidatingReceiver.receive))
        let host = try AppKitHost(slider)
        defer { host.close() }
        let volume = try host.byRole(.slider).exactlyOne()
        receiver.duringCheck = { slider.allowIncrement = false }
        expectFailure(.unsupported) { try volume.requestAdjustment(.increment) }
        #expect(!slider.allowIncrement)
        #expect(slider.doubleValue == 5)
        #expect(receiver.calls == 0)
        try host.checkIsolation()
    }

    @Test func validatingTheTargetCanCoverAPreviouslyHittableButton() throws {
        let receiver = ValidatingReceiver()
        let root = NSView()
        let button = NSButton(
            checkboxWithTitle: "Pin", target: receiver, action: #selector(ValidatingReceiver.receive))
        button.sizeToFit()
        root.addSubview(button)
        let host = try AppKitHost(root)
        defer { host.close() }
        let pin = try host.byRole(.checkBox, name: "Pin").exactlyOne()
        try #require(try pin.geometry().isCenterHittable)
        receiver.duringCheck = { root.addSubview(NSView(frame: button.frame)) }
        expectFailure(.notHittable) { try pin.press(requiringCenterHit: true) }
        #expect(try !pin.geometry().isCenterHittable)
        #expect(button.state == .off)
        #expect(receiver.calls == 0)
        try host.checkIsolation()
    }

    @Test func anAlreadyDisabledFieldCannotEnableItselfDuringTargetLookup() throws {
        let receiver = ValidatingReceiver()
        let field = ValidatedField(string: "")
        field.target = receiver
        field.action = #selector(ValidatingReceiver.receive)
        let host = try AppKitHost(field)
        defer { host.close() }
        let item = try host.byRole(.textField).exactlyOne()
        try item.focusForEditing()
        let editor = try #require(field.currentEditor())
        field.available = false
        receiver.duringCheck = { field.available = true }
        expectFailure(.disabled) { try host.insertText("x") }
        #expect(!field.available)
        #expect(try item.hasFocusNow())
        #expect(receiver.calls == 0)
        #expect(editor.string.isEmpty)
        try host.checkIsolation()
    }

    @Test func keyboardValidationCannotMoveAnInertReceiverUnderAReadOnlyOwner() throws {
        let receiver = ValidatingReceiver()
        let root = NSView()
        let stepper = NSStepper()
        // This child only counts calls. It never forwards to the stepper.
        let child = InertKeyReceiver()
        child.target = receiver
        child.action = #selector(ValidatingReceiver.receive)
        root.addSubview(stepper)
        root.addSubview(child)
        let host = try AppKitHost(root)
        defer { host.close() }
        try #require(child.window?.makeFirstResponder(child) == true)
        receiver.duringCheck = { stepper.addSubview(child) }
        expectFailure(.unsupported) { _ = try host.performKeyEquivalent(.return) }
        #expect(child.superview === stepper)
        #expect(child.deliveries == 0)
        #expect(receiver.calls == 0)
        try host.checkIsolation()
    }

    @Test func preflightCannotEnableAPreviouslyUncheckedEndEditAction() throws {
        let receiver = ValidatingReceiver()
        let (root, _, first, next) = makeFields()
        first.cell?.sendsActionOnEndEditing = false
        first.target = receiver
        first.action = #selector(ValidatingReceiver.receive)
        let host = try AppKitHost(root)
        defer { host.close() }
        let name = try host.byRole(.textField, name: "Name").exactlyOne()
        let memo = try host.byRole(.textField, name: "Memo").exactlyOne()
        try name.focusForEditing()
        try host.typePrintableASCII("Ann")
        try #require(try memo.geometry().isCenterHittable)
        next.onHit = { first.cell?.sendsActionOnEndEditing = true }
        expectFailure(.stale) { try memo.focusForEditing(requiringCenterHit: true) }
        #expect(first.cell?.sendsActionOnEndEditing == true)
        #expect(try name.hasFocusNow())
        #expect(receiver.calls == 0)
        #expect(first.currentEditor()?.string == "Ann")
        #expect(next.currentEditor() == nil)
        try host.checkIsolation()
    }

    @Test func aFocusRequestCannotOverwriteAFocusTransferDuringHitTesting() throws {
        let (root, _, first, next) = makeFields()
        let host = try AppKitHost(root)
        defer { host.close() }
        let name = try host.byRole(.textField, name: "Name").exactlyOne()
        let memo = try host.byRole(.textField, name: "Memo").exactlyOne()
        next.onHit = { _ = root.window?.makeFirstResponder(first) }
        expectFailure(.noFocus) { try memo.focusForEditing(requiringCenterHit: true) }
        #expect(try name.hasFocusNow())
        #expect(next.currentEditor() == nil)
        try host.checkIsolation()
    }

    @Test func aNewCoverFromTheHitTestCannotAuthorizeFocus() throws {
        let (root, group, first, next) = makeFields()
        let host = try AppKitHost(root)
        defer { host.close() }
        let name = try host.byRole(.textField, name: "Name").exactlyOne()
        let memo = try host.byRole(.textField, name: "Memo").exactlyOne()
        try name.focusForEditing()
        try host.typePrintableASCII("abc")
        let editor = try #require(first.currentEditor())
        next.onHit = { group.addSubview(NSView(frame: next.frame)) }
        expectFailure(.notHittable) { try memo.focusForEditing(requiringCenterHit: true) }
        #expect(try memo.geometry().centerHit == .missed)
        #expect(try name.hasFocusNow())
        #expect(first.currentEditor() === editor)
        #expect(editor.string == "abc")
        #expect(next.currentEditor() == nil)
        try host.checkIsolation()
    }

    private func makeFields() -> (NSView, NSView, NSTextField, HitField) {
        let first = NSTextField(string: "")
        first.setAccessibilityLabel("Name")
        let next = HitField(string: "")
        next.setAccessibilityLabel("Memo")
        first.frame = NSRect(x: 20, y: 100, width: 180, height: 24)
        next.frame = NSRect(x: 20, y: 12, width: 180, height: 24)
        let group = NSView(frame: NSRect(x: 0, y: 0, width: 240, height: 52))
        group.setAccessibilityElement(true)
        group.setAccessibilityRole(.group)
        group.setAccessibilityLabel("Invoice")
        group.addSubview(next)
        let root = NSView()
        root.addSubview(first)
        root.addSubview(group)
        return (root, group, first, next)
    }
}

private final class ValidatedField: NSTextField {
    var available = true
    override func isAccessibilityEnabled() -> Bool { available && super.isAccessibilityEnabled() }
}

@MainActor
private final class ValidatingReceiver: NSObject {
    var duringCheck: (() -> Void)?
    var calls = 0
    @objc func receive(_ sender: NSControl) { calls += 1 }

    nonisolated override func responds(to selector: Selector!) -> Bool {
        if selector == #selector(receive) {
            MainActor.assumeIsolated {
                let change = duringCheck
                duringCheck = nil
                change?()
            }
        }
        return super.responds(to: selector)
    }
}

private final class PermissionButton: NSButton {
    var allowPress = true
    override func isAccessibilitySelectorAllowed(_ selector: Selector) -> Bool {
        if selector == #selector(NSAccessibilityProtocol.accessibilityPerformPress) { return allowPress }
        return super.isAccessibilitySelectorAllowed(selector)
    }
}

private final class PermissionSlider: NSSlider {
    var allowIncrement = true
    override func isAccessibilitySelectorAllowed(_ selector: Selector) -> Bool {
        if selector == #selector(NSAccessibilityProtocol.accessibilityPerformIncrement) {
            return allowIncrement
        }
        return super.isAccessibilitySelectorAllowed(selector)
    }
}

private final class InertKeyReceiver: NSButton {
    var deliveries = 0
    override var acceptsFirstResponder: Bool { true }
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        deliveries += 1
        return true
    }
}

private final class HitField: NSTextField {
    var onHit: (() -> Void)?
    override func hitTest(_ point: NSPoint) -> NSView? {
        let result = super.hitTest(point)
        let action = onHit
        onHit = nil
        action?()
        return result
    }
}
