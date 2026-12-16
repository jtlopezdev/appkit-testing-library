import AppKit
import AppKitTesting
import Testing

@MainActor
struct ControlCellTests {
    enum Path: CaseIterable { case direct, button, cell, accessibility }
    enum Operation: CaseIterable { case submit, focus, adjust }

    @Test(arguments: [false, true])
    func returnReachesTheDefaultButtonWhenTheFormListsItOrItsCell(exposeCell: Bool) throws {
        let form = Receiver()
        let button = NSButton(title: "Apply", target: form, action: #selector(Receiver.receive))
        button.frame = NSRect(x: 20, y: 20, width: 120, height: 34)
        button.keyEquivalent = "\r"
        form.addSubview(button)
        let cell = try #require(button.cell)
        if exposeCell {
            form.setAccessibilityChildren([cell])
        } else {
            form.setAccessibilityChildren([button])
        }
        let host = try AppKitHost(form)
        defer { host.close() }
        let apply = try host.byRole(.button, name: "Apply").exactlyOne()
        #expect(apply.atLookup.isEnabled)
        #expect(try apply.geometry().frame == button.frame)
        #expect(cell.controlView === button)
        #expect(form.window?.defaultButtonCell === cell)
        #expect(try apply.performKeyEquivalent(.return))
        #expect(form.calls == 1)
        #expect(try host.byRole(.button, name: "Apply").read().isEnabled)
        #expect(cell.controlView === button)
        try host.checkIsolation()
    }

    @Test(arguments: Operation.allCases, [false, true])
    func editorsAndSlidersCanSendThePrimaryCellAction(_ operation: Operation, hideAction: Bool) throws {
        let local = Receiver()
        let remote = Receiver()
        let host = try AppKitHost(local)
        let other = try AppKitHost(remote)
        defer {
            host.close()
            other.close()
        }
        let field = IndirectField()
        field.setAccessibilityLabel("Entry")
        field.cell?.sendsActionOnEndEditing = true
        let next = NSTextField()
        next.setAccessibilityLabel("Next")
        let slider = IndirectSlider(value: 5, minValue: 0, maxValue: 10, target: nil, action: nil)
        for (i, control) in [field, next, slider].enumerated() {
            control.frame = NSRect(x: 20, y: 20 + i * 50, width: 180, height: 26)
            local.addSubview(control)
        }
        let entry = try host.byRole(.textField, name: "Entry").exactlyOne()
        if operation != .adjust {
            try entry.focusForEditing()
            try host.typePrintableASCII("draft")
        }
        let control: NSControl = operation == .adjust ? slider : field
        control.target = remote
        control.action = #selector(Receiver.receive)
        field.reportedTarget = hideAction ? nil : local
        field.hideAction = hideAction
        slider.reportedTarget = field.reportedTarget
        slider.hideAction = hideAction
        try #require(control.cell?.target === remote && control.cell?.action == #selector(Receiver.receive))
        expectFailure(.isolation) {
            switch operation {
            case .submit: try host.pressKey(.return)
            case .focus: try host.byRole(.textField, name: "Next").exactlyOne().focusForEditing()
            case .adjust: try host.byRole(.slider).exactlyOne().requestAdjustment(.increment)
            }
        }
        #expect(local.calls == 0 && remote.calls == 0)
        #expect(slider.doubleValue == 5)
        if operation != .adjust {
            #expect(try entry.hasFocusNow())
            #expect(field.currentEditor()?.string == "draft")
        }
        try host.checkIsolation()
        try other.checkIsolation()
    }

    @Test func closingAnEditorAlsoSuspendsACellActionHiddenByItsControl() throws {
        let remote = Receiver()
        let other = try AppKitHost(remote)
        defer { other.close() }
        let field = IndirectField()
        field.cell?.sendsActionOnEndEditing = true
        let host = try AppKitHost(field)
        defer { host.close() }
        try host.byRole(.textField).exactlyOne().focusForEditing()
        try host.typePrintableASCII("pending")
        field.target = remote
        field.action = #selector(Receiver.receive)
        field.hideAction = true
        try #require(field.action == nil && field.cell?.action == #selector(Receiver.receive))
        try host.checkIsolation()
        host.close()
        #expect(remote.calls == 0)
        #expect(field.cell?.target === remote && field.cell?.action == #selector(Receiver.receive))
        #expect(field.window == nil)
        try other.checkIsolation()
    }

    @Test(arguments: Path.allCases, [false, true])
    func aControlCanReportALocalTargetWhileItsCellDispatchesElsewhere(
        _ path: Path, shortcut: Bool
    ) throws {
        let local = Receiver()
        let remote = Receiver()
        let host = try AppKitHost(local)
        let other = try AppKitHost(remote)
        defer {
            host.close()
            other.close()
        }
        let finish = IndirectButton(
            checkboxWithTitle: "Finish", target: remote, action: #selector(Receiver.receive))
        finish.reportedTarget = local
        finish.keyEquivalent = "f"
        finish.keyEquivalentModifierMask = .command
        let cell = try #require(finish.cell)
        let start = NSButton(
            checkboxWithTitle: "Start", target: finish, action: #selector(NSControl.performClick(_:)))
        if path == .cell { start.target = cell }
        if path == .accessibility {
            start.action = #selector(NSAccessibilityProtocol.accessibilityPerformPress)
        }
        start.keyEquivalent = "s"
        start.keyEquivalentModifierMask = .command
        local.addSubview(start)
        local.addSubview(finish)
        try #require(finish.target === local && cell.target === remote)
        let button = try host.byRole(.checkBox, name: path == .direct ? "Finish" : "Start").exactlyOne()
        expectFailure(.isolation) {
            if shortcut {
                _ = try button.performKeyEquivalent(command: path == .direct ? "f" : "s")
            } else {
                try button.press()
            }
        }
        #expect(start.state == .off && finish.state == .off)
        #expect(local.calls == 0 && remote.calls == 0)
        try host.checkIsolation()
        try other.checkIsolation()
    }

    @Test(arguments: [true, false])
    func disagreeingLocalActionsAreAmbiguousEvenIfOneIsNil(_ hidden: Bool) throws {
        let local = Receiver()
        let button = IndirectButton(
            checkboxWithTitle: "Send", target: local, action: #selector(Receiver.receive))
        let alternate = Receiver()
        if hidden { button.hideAction = true } else { button.reportedTarget = alternate }
        local.addSubview(button)
        let host = try AppKitHost(local)
        defer { host.close() }
        let send = try host.byRole(.checkBox).exactlyOne()
        try #require(button.action != button.cell?.action || button.target !== button.cell?.target)
        expectFailure(.unsupported) { try send.press() }
        #expect(local.calls == 0 && alternate.calls == 0)
        #expect(button.state == .off)
        try host.checkIsolation()
    }

    @Test(arguments: [false, true])
    func aCellCannotChangeAfterAConsistentTargetCheck(forwarded: Bool) throws {
        let local = Receiver()
        let remote = Receiver()
        let host = try AppKitHost(local)
        let other = try AppKitHost(remote)
        defer {
            host.close()
            other.close()
        }
        let finish = IndirectButton(
            checkboxWithTitle: "Finish", target: local, action: #selector(Receiver.receive))
        finish.reportedTarget = local
        let start = NSButton(
            checkboxWithTitle: "Start", target: finish, action: #selector(NSControl.performClick(_:)))
        local.addSubview(start)
        local.addSubview(finish)
        let check = try host.byRole(.checkBox, name: forwarded ? "Start" : "Finish").exactlyOne()
        let cell = try #require(finish.cell)
        local.onCheck = { cell.target = remote }
        expectFailure(.stale) { try check.press() }
        #expect(finish.target === local && cell.target === remote)
        #expect(start.state == .off && finish.state == .off)
        #expect(local.calls == 0 && remote.calls == 0)
        try host.checkIsolation()
        try other.checkIsolation()
    }
}

private final class IndirectField: NSTextField {
    weak var reportedTarget: Receiver?
    var hideAction = false
    override func abortEditing() -> Bool { false }

    override var target: AnyObject? {
        get { reportedTarget ?? super.target }
        set { super.target = newValue }
    }

    override var action: Selector? {
        get { hideAction ? nil : super.action }
        set { super.action = newValue }
    }
}

private final class IndirectSlider: NSSlider {
    weak var reportedTarget: Receiver?
    var hideAction = false

    override var target: AnyObject? {
        get { reportedTarget ?? super.target }
        set { super.target = newValue }
    }

    override var action: Selector? {
        get { hideAction ? nil : super.action }
        set { super.action = newValue }
    }
}

private final class IndirectButton: NSButton {
    weak var reportedTarget: Receiver?
    var hideAction = false

    override var target: AnyObject? {
        get { reportedTarget ?? super.target }
        set { super.target = newValue }
    }

    override var action: Selector? {
        get { hideAction ? nil : super.action }
        set { super.action = newValue }
    }
}

private final class Receiver: NSView {
    var calls = 0
    var onCheck: (() -> Void)?

    @objc func receive(_ sender: NSControl) { calls += 1 }

    nonisolated override func responds(to selector: Selector!) -> Bool {
        if selector == #selector(Receiver.receive) {
            MainActor.assumeIsolated {
                let change = onCheck
                onCheck = nil
                change?()
            }
        }
        return super.responds(to: selector)
    }
}
