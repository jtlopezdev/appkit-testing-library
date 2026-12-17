// SPDX-FileCopyrightText: 2026 AppKitTesting contributors
// SPDX-License-Identifier: MPL-2.0

import AppKit
import AppKitTesting
import Testing

@MainActor
struct ForwardedReceiverTests {
    @Test func aVirtualMenuActionIsRejectedBeforePressingItsSource() throws {
        let menu = MenuReceipt()
        let trigger = NSButton(
            checkboxWithTitle: "Options", target: menu,
            action: #selector(NSAccessibilityProtocol.accessibilityPerformShowMenu))
        menu.setAccessibilityParent(trigger)
        let host = try AppKitHost(trigger)
        defer { host.close() }

        let options = host.byRole(.checkBox, name: "Options")
        let message = expectFailure(.unsupported) { try options.exactlyOne().press() }
        #expect(message.contains("menu"))
        #expect(menu.calls == 0)
        #expect(trigger.state == .off)
        #expect(try options.read().checkState == .off)
        try host.checkIsolation()
    }

    enum Destination: CaseIterable { case local, disabled, foreign }

    @Test(arguments: Destination.allCases)
    func aButtonCanForwardAClickToASwitch(_ destination: Destination) throws {
        let root = SwitchReceipt()
        let remote = SwitchReceipt()
        let other = try AppKitHost(remote)
        defer { other.close() }
        let toggle = NSSwitch(frame: NSRect(x: 20, y: 70, width: 40, height: 24))
        toggle.setAccessibilityLabel("Updates")
        toggle.target = destination == .foreign ? remote : root
        toggle.action = #selector(SwitchReceipt.changed)
        toggle.isEnabled = destination != .disabled
        let source = NSButton(
            checkboxWithTitle: "Apply", target: toggle, action: #selector(NSControl.performClick(_:)))
        source.sizeToFit()
        root.addSubview(source)
        root.addSubview(toggle)
        let host = try AppKitHost(root)
        defer { host.close() }
        let apply = host.byRole(.checkBox, name: "Apply")
        let updates = host.byRole(.button, name: "Updates", subrole: .switch)
        try #require(try updates.read().isEnabled == (destination != .disabled))
        try #require(try updates.read().checkState == .off)
        try #require(try apply.read().checkState == .off)

        if destination == .foreign {
            expectFailure(.isolation) { try apply.exactlyOne().press() }
        } else {
            try apply.exactlyOne().press()
        }
        #expect(source.state == (destination == .foreign ? .off : .on))
        #expect(try apply.read().checkState == (destination == .foreign ? .off : .on))
        // The enabled source sends performClick: even to a disabled NSSwitch.
        #expect(toggle.isEnabled == (destination != .disabled))
        #expect(toggle.state == (destination == .foreign ? .off : .on))
        #expect(try updates.read().checkState == (destination == .foreign ? .off : .on))
        #expect(root.states == (destination == .foreign ? [] : [.on]))
        #expect(remote.states.isEmpty)
        try host.checkIsolation()
        try other.checkIsolation()
    }
}

// An inert accessibility action. Even a regression can only increment this counter.
private final class MenuReceipt: NSAccessibilityElement {
    var calls = 0
    override func accessibilityPerformShowMenu() -> Bool {
        calls += 1
        return true
    }
}

private final class SwitchReceipt: NSView {
    var states: [NSControl.StateValue] = []
    @objc func changed(_ sender: NSSwitch) { states.append(sender.state) }
}
