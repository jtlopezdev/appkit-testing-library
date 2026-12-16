import AppKit
import AppKitTesting
import Testing

@MainActor
struct ForwardedActionTests {
    enum Input: CaseIterable { case press, shortcut, adjust, submit, focus }
    enum Link: CaseIterable { case click, cell, press, twoButtons }
    enum Change: CaseIterable { case swap, disable, detach, cell }

    @Test func aForwardedCellMustStillBelongToItsOriginalControl() throws {
        let form = Form()
        let relay = CountingReceiver(
            checkboxWithTitle: "Relay", target: form, action: #selector(Form.receive))
        let start = NSButton(
            checkboxWithTitle: "Start", target: relay, action: #selector(NSControl.performClick(_:)))
        let replacement = NSButton()
        form.install([start, relay, replacement])
        form.setAccessibilityChildren([try #require(start.cell)])
        let host = try AppKitHost(form)
        defer { host.close() }
        let cell = try #require(relay.cell)
        defer { cell.controlView = relay }
        let trigger = try host.byRole(.checkBox, name: "Start").exactlyOne()
        relay.onCheck = { cell.controlView = replacement }
        expectFailure(.stale) { try trigger.press() }
        #expect(relay.cell === cell && cell.controlView === replacement)
        #expect(relay.clicks == 0 && start.state == .off)
        try host.checkIsolation()
    }

    @Test func nativePresentationActionsStopBeforeTheFirstClick() throws {
        let panel = Form()
        let relay = CountingReceiver()
        let start = NSButton(
            checkboxWithTitle: "Start", target: relay, action: #selector(NSControl.performClick(_:)))
        panel.install([start, relay])
        let host = try AppKitHost(panel)
        defer { host.close() }
        let window = try #require(panel.window)
        let controller = NSWindowController(windowNibName: "Unused")
        try #require(!controller.isWindowLoaded)
        let cell = try #require(start.cell)
        let showMenu = #selector(NSAccessibilityProtocol.accessibilityPerformShowMenu)
        // Keep the receiver type explicit. Swift 6.2.3 can abort when #require
        // expands a dynamic responds(to:) call on AnyObject.
        let routes: [(NSObject, Selector)] = [
            (window, #selector(NSWindow.makeKeyAndOrderFront(_:))),
            (window, #selector(NSWindow.orderFront(_:))),
            (window, #selector(NSWindow.orderBack(_:))),
            (window, #selector(NSWindow.orderFrontRegardless)),
            (window, #selector(NSWindow.makeKey)),
            (window, #selector(NSWindow.makeMain)),
            (window, #selector(NSWindow.toggleFullScreen(_:))),
            (window, #selector(NSWindow.deminiaturize(_:))),
            (controller, #selector(NSWindowController.showWindow(_:))),
            (start, showMenu),
            (cell, showMenu),
        ]
        for (target, action) in routes {
            // Only the counter can be invoked, even if the preflight fails.
            try #require(target.responds(to: action))
            relay.target = target
            relay.action = action
            let check = try host.byRole(.checkBox, name: "Start").exactlyOne()
            expectFailure(.unsupported) { try check.press() }
            #expect(start.state == .off && relay.clicks == 0)
            #expect(!controller.isWindowLoaded)
            try host.checkIsolation()
        }
    }

    @Test func nativeTextTransferActionsCannotReachTheGeneralPasteboard() throws {
        let panel = Form()
        let relay = CountingReceiver()
        let start = NSButton(
            checkboxWithTitle: "Start", target: relay, action: #selector(NSControl.performClick(_:)))
        panel.install([start, relay])
        let notes = NSTextView(frame: NSRect(x: 0, y: 200, width: 200, height: 100))
        panel.addSubview(notes)
        let host = try AppKitHost(panel)
        defer { host.close() }
        // Inspect only the selector. The inert relay never invokes any of these.
        relay.target = notes
        for action in [
            #selector(NSText.copy(_:)), #selector(NSText.cut(_:)), #selector(NSText.paste(_:)),
            #selector(NSText.copyFont(_:)), #selector(NSText.pasteFont(_:)),
            #selector(NSText.copyRuler(_:)), #selector(NSText.pasteRuler(_:)),
            #selector(NSTextView.pasteAsPlainText(_:)), #selector(NSTextView.pasteAsRichText(_:)),
        ] {
            try #require(notes.responds(to: action))
            relay.action = action
            expectFailure(.unsupported) { try host.byRole(.checkBox, name: "Start").exactlyOne().press() }
            #expect(start.state == .off && relay.clicks == 0)
            try host.checkIsolation()
        }
    }

    @Test func aCustomActionCanHaveTheSameNameAsANativeClick() throws {
        let form = Form()
        let start = NSButton(checkboxWithTitle: "Start", target: form, action: #selector(Form.performClick))
        form.install([start])
        let host = try AppKitHost(form)
        defer { host.close() }
        try host.byRole(.checkBox, name: "Start").exactlyOne().press()
        #expect(form.received == ["Start"])
        #expect(start.state == .on)
        try host.checkIsolation()
    }

    @Test func selectorNamesAloneDoNotIdentifyNativePresentationOrEditing() throws {
        let form = Form()
        let copy = NSButton(checkboxWithTitle: "Copy", target: form, action: #selector(Form.copyRecord))
        let open = NSButton(checkboxWithTitle: "Open", target: form, action: #selector(Form.showWindow))
        form.install([copy, open])
        let host = try AppKitHost(form)
        defer { host.close() }
        try host.byRole(.checkBox, name: "Copy").exactlyOne().press()
        #expect(form.received == ["Copy"])
        try host.byRole(.checkBox, name: "Open").exactlyOne().press()
        #expect(form.received == ["Copy", "Open"])
        try host.checkIsolation()
    }

    @Test func aKnownForeignReceiverShouldNotBeAskedToResolveTheAction() throws {
        let panel = Form()
        let remote = Form()
        let host = try AppKitHost(panel)
        let other = try AppKitHost(remote)
        defer {
            host.close()
            other.close()
        }
        let start = NSButton(checkboxWithTitle: "Start", target: remote, action: #selector(Form.receive))
        panel.install([start])
        let check = try host.byRole(.checkBox, name: "Start").exactlyOne()
        remote.queries = 0
        expectFailure(.isolation) { try check.press() }
        #expect(remote.queries == 0 && remote.received.isEmpty)
        #expect(start.state == .off)
        try host.checkIsolation()
        try other.checkIsolation()
    }

    @Test func aDisabledLocalDestinationKeepsItsNativeNoOp() throws {
        let form = Form()
        let relay = NSButton(checkboxWithTitle: "Finish", target: form, action: #selector(Form.receive))
        relay.isEnabled = false
        let start = NSButton(
            checkboxWithTitle: "Start", target: relay, action: #selector(NSControl.performClick(_:)))
        form.install([start, relay])
        let host = try AppKitHost(form)
        defer { host.close() }
        try host.byRole(.checkBox, name: "Start").exactlyOne().press()
        #expect(start.state == .on && relay.state == .off)
        #expect(form.received.isEmpty)
        try host.checkIsolation()
    }

    @Test(arguments: [false, true])
    func searchCancellationFollowsTheCancelCellsNativeReceiver(remote: Bool) throws {
        let local = Form()
        let destination = Form()
        let host = try AppKitHost(local)
        let other = try AppKitHost(destination)
        defer {
            host.close()
            other.close()
        }
        let search = NSSearchField()
        search.sendsWholeSearchString = true
        search.setAccessibilityLabel("Find")
        let relay = NSButton(
            checkboxWithTitle: "Finish", target: remote ? destination : local, action: #selector(Form.receive)
        )
        local.install([search, relay])
        let field = try host.byRole(.textField, name: "Find").exactlyOne()
        try field.focusForEditing()
        try host.typePrintableASCII("sample")
        let cancel = try #require((search.cell as? NSSearchFieldCell)?.cancelButtonCell)
        cancel.target = relay
        cancel.action = #selector(NSControl.performClick(_:))
        if remote {
            expectFailure(.isolation) { try host.pressKey(.escape) }
            #expect(local.received.isEmpty && relay.state == .off)
        } else {
            try host.pressKey(.escape)
            #expect(local.received == ["Finish"] && relay.state == .on)
        }
        #expect(destination.received.isEmpty)
        #expect(search.currentEditor()?.string == "sample")
        #expect(try field.hasFocusNow())
        try host.checkIsolation()
        try other.checkIsolation()
    }

    @Test(arguments: Change.allCases)
    func anIntermediateControlCannotChangeDuringValidation(_ change: Change) throws {
        let local = Form()
        let remote = Form()
        let host = try AppKitHost(local)
        let other = try AppKitHost(remote)
        defer {
            host.close()
            other.close()
        }
        let relay = CountingReceiver(
            checkboxWithTitle: "Relay", target: local, action: #selector(Form.receive))
        let start = NSButton(
            checkboxWithTitle: "Start", target: relay, action: #selector(NSControl.performClick(_:)))
        local.install([start, relay])
        let button = try host.byRole(.checkBox, name: "Start").exactlyOne()
        let original = try #require(relay.cell)
        relay.onCheck = {
            switch change {
            case .swap: relay.target = remote
            case .disable: relay.isEnabled = false
            case .detach: relay.removeFromSuperview()
            case .cell: relay.cell = original.copy() as? NSCell
            }
        }
        expectFailure(.stale) { try button.press() }
        #expect(relay.onCheck == nil)
        #expect(start.state == .off && relay.clicks == 0)
        #expect(local.received.isEmpty && remote.received.isEmpty)
        try host.checkIsolation()
        try other.checkIsolation()
    }

    @Test func forwardingCyclesAndImplicitActionsStopBeforeTheFirstClick() throws {
        for cycle in [false, true] {
            let local = Form()
            let host = try AppKitHost(local)
            defer { host.close() }
            let relay = CountingReceiver()
            let start = NSButton(
                checkboxWithTitle: "Start", target: relay, action: #selector(NSControl.performClick(_:)))
            local.install([start, relay])
            relay.action = cycle ? #selector(NSControl.performClick(_:)) : #selector(Form.receive)
            if cycle { relay.target = start }
            expectFailure(.unsupported) { try host.byRole(.checkBox, name: "Start").exactlyOne().press() }
            #expect(start.state == .off && relay.clicks == 0)
            #expect(local.received.isEmpty)
            try host.checkIsolation()
        }
    }

    @Test func anInertReceiverCannotAuthorizeAnUnsupportedNextLink() throws {
        // No action reaches the last control, even if preflight is broken.
        for control: NSControl in [NSStepper(), NSSegmentedControl(), NSPopUpButton()] {
            let panel = Form()
            let relay = CountingReceiver()
            let start = NSButton(
                checkboxWithTitle: "Start", target: relay, action: #selector(NSControl.performClick(_:)))
            panel.install([start, relay, control])
            relay.target = control
            relay.action = #selector(NSControl.performClick(_:))
            let host = try AppKitHost(panel)
            defer { host.close() }
            expectFailure(.unsupported) { try host.byRole(.checkBox, name: "Start").exactlyOne().press() }
            #expect(relay.clicks == 0 && start.state == .off)
            try host.checkIsolation()
        }
    }

    @Test(arguments: Input.allCases, Link.allCases)
    func anExplicitLocalReceiverCanStillForwardIntoAnotherWindow(_ input: Input, link: Link) throws {
        for crossWindow in [true, false] {
            let panel = Form()
            let remote = Form()
            let host = try AppKitHost(panel)
            let other = try AppKitHost(remote)
            defer {
                host.close()
                other.close()
            }
            let source = NSButton(checkboxWithTitle: "Start", target: nil, action: nil)
            source.keyEquivalent = "s"
            source.keyEquivalentModifierMask = .command
            let via = NSButton(checkboxWithTitle: "Relay", target: nil, action: nil)
            let finish = NSButton(
                checkboxWithTitle: "Finish", target: crossWindow ? remote : panel,
                action: #selector(Form.receive))
            let title = NSTextField()
            let notes = NSTextField()
            title.setAccessibilityLabel("Title")
            notes.setAccessibilityLabel("Notes")
            let slider = NSSlider(value: 5, minValue: 0, maxValue: 10, target: nil, action: nil)
            panel.install([source, via, finish, title, notes, slider])
            let start = try host.byRole(.checkBox, name: "Start").exactlyOne()
            let volume = try host.byRole(.slider).exactlyOne()
            let field = try host.byRole(.textField, name: "Title").exactlyOne()
            let next = try host.byRole(.textField, name: "Notes").exactlyOne()
            let control: NSControl
            switch input {
            case .adjust: control = slider
            case .focus, .submit:
                title.cell?.sendsActionOnEndEditing = true
                try field.focusForEditing()
                try host.typePrintableASCII("draft")
                control = title
            default: control = source
            }
            switch link {
            case .click, .press: control.target = finish
            case .cell:
                let cell = try #require(finish.cell)
                control.target = cell
            case .twoButtons:
                via.target = finish
                via.action = #selector(NSControl.performClick(_:))
                control.target = via
            }
            control.action =
                link == .press
                ? #selector(NSAccessibilityProtocol.accessibilityPerformPress)
                : #selector(NSControl.performClick(_:))

            func perform() throws {
                switch input {
                case .press: try start.press(requiringCenterHit: true)
                case .shortcut: #expect(try start.performKeyEquivalent(command: "s"))
                case .adjust: try volume.requestAdjustment(.increment)
                case .submit: try host.pressKey(.return)
                case .focus: try next.focusForEditing()
                }
            }
            if crossWindow {
                expectFailure(.isolation) { try perform() }
                #expect(panel.received.isEmpty && remote.received.isEmpty)
                #expect(source.state == .off && via.state == .off && finish.state == .off)
                #expect(slider.doubleValue == 5)
                if control === title {
                    #expect(try field.hasFocusNow())
                    #expect(title.currentEditor()?.string == "draft")
                }
            } else {
                try perform()
                #expect(panel.received == ["Finish"] && remote.received.isEmpty)
                #expect(finish.state == .on)
                #expect(via.state == (link == .twoButtons ? .on : .off))
                #expect(source.state == (control === source ? .on : .off))
                if control === slider { #expect(slider.doubleValue > 5) }
                if input == .focus { #expect(try next.hasFocusNow()) }
            }
            try host.checkIsolation()
            try other.checkIsolation()
        }
    }

    @Test(arguments: Adjustment.allCases, [true, false])
    func aButtonCanForwardAnAXAdjustmentToASliderOrItsCell(
        _ direction: Adjustment, useCell: Bool
    ) throws {
        for crossWindow in [true, false] {
            let local = Form()
            let remote = Form()
            let host = try AppKitHost(local)
            let other = try AppKitHost(remote)
            defer {
                host.close()
                other.close()
            }
            let slider = NSSlider(
                value: 5, minValue: 0, maxValue: 10, target: crossWindow ? remote : local,
                action: #selector(Form.receive))
            let button = NSButton(checkboxWithTitle: "Slide", target: nil, action: nil)
            local.install([slider, button])
            if useCell {
                let cell = try #require(slider.cell)
                button.target = cell
            } else {
                button.target = slider
            }
            button.action =
                direction == .increment
                ? #selector(NSAccessibilityProtocol.accessibilityPerformIncrement)
                : #selector(NSAccessibilityProtocol.accessibilityPerformDecrement)
            let slide = try host.byRole(.checkBox, name: "Slide").exactlyOne()
            if crossWindow {
                expectFailure(.isolation) { try slide.press() }
                #expect(slider.doubleValue == 5 && button.state == .off)
                #expect(local.received.isEmpty && remote.received.isEmpty)
            } else {
                try slide.press()
                #expect(button.state == .on)
                #expect(direction == .increment ? slider.doubleValue > 5 : slider.doubleValue < 5)
                #expect(local.received == ["Slider"] && remote.received.isEmpty)
            }
            try host.checkIsolation()
            try other.checkIsolation()
        }
    }
}

// Never forward a cycle, implicit action or unsafe native activation. A bug
// can at most deliver one inert click into this counter.
private final class CountingReceiver: NSButton {
    var clicks = 0
    var onCheck: (() -> Void)?

    override func performClick(_ sender: Any?) { clicks += 1 }

    nonisolated override func responds(to selector: Selector!) -> Bool {
        if selector == #selector(NSControl.performClick(_:)) {
            MainActor.assumeIsolated {
                let change = onCheck
                onCheck = nil
                change?()
            }
        }
        return super.responds(to: selector)
    }
}

private final class Form: NSView {
    var received: [String] = []
    var queries = 0

    nonisolated override func responds(to selector: Selector!) -> Bool {
        if selector == #selector(Form.receive) {
            MainActor.assumeIsolated { queries += 1 }
        }
        return super.responds(to: selector)
    }

    @objc func performClick(_ sender: NSControl) { receive(sender) }
    @objc(copy:) func copyRecord(_ sender: NSControl) { receive(sender) }
    @objc func showWindow(_ sender: NSControl) { receive(sender) }

    func install(_ controls: [NSControl]) {
        for (i, control) in controls.enumerated() {
            control.frame = NSRect(x: 20, y: 20 + i * 50, width: 160, height: 26)
            if control is NSButton { control.sizeToFit() }
            addSubview(control)
        }
    }

    @objc func receive(_ sender: NSControl) {
        received.append((sender as? NSButton)?.title ?? (sender is NSSlider ? "Slider" : "Unexpected sender"))
    }
}
