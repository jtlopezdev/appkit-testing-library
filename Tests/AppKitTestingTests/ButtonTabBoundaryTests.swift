// SPDX-FileCopyrightText: 2026 AppKitTesting contributors
// SPDX-License-Identifier: MPL-2.0

import AppKit
import AppKitTesting
import Testing

@MainActor
struct ButtonTabBoundaryTests {
    enum Stroke: CaseIterable {
        case tab, shiftedTab, backTab, shiftedBackTab

        var key: Key {
            self == .tab || self == .shiftedTab ? .tab : .shiftTab
        }

        var flags: NSEvent.ModifierFlags {
            self == .shiftedTab || self == .shiftedBackTab ? .shift : []
        }
    }

    @Test(arguments: Stroke.allCases, [false, true])
    func buttonNavigationIsRefusedBeforeDelivery(_ stroke: Stroke, option: Bool) throws {
        let flags = option ? stroke.flags.union(.option) : stroke.flags
        let button = TabReceipt(title: "Add task", target: nil, action: nil)
        let host = try AppKitHost(button)
        defer { host.close() }
        let window = try #require(button.window)
        try #require(window.makeFirstResponder(button))
        try #require(window.firstResponder === button)
        let reason = expectFailure(.unsupported) { try host.pressKey(stroke.key, modifiers: flags) }
        #expect(reason.contains("Tab") && reason.contains("button"))
        #expect(button.events.isEmpty)
        #expect(window.firstResponder === button)
        try host.checkIsolation()
    }

    @Test(arguments: Stroke.allCases)
    func aButtonStillGetsTheReleaseWhenTheFieldYieldsFocus(_ stroke: Stroke) throws {
        let root = NSView()
        let field = NSTextField(string: "")
        field.frame = NSRect(x: 20, y: 100, width: 160, height: 24)
        field.setAccessibilityLabel("Task")
        let button = TabReceipt(title: "Add task", target: nil, action: nil)
        button.frame = NSRect(x: 20, y: 60, width: 120, height: 30)
        root.addSubview(field)
        root.addSubview(button)
        let host = try AppKitHost(root)
        defer { host.close() }
        field.nextKeyView = button
        button.nextKeyView = field
        try host.byRole(.textField, name: "Task").exactlyOne().focusForEditing()
        try host.typePrintableASCII("zz")
        try #require(try host.byRole(.textField, name: "Task").exactlyOne().hasFocusNow())
        try host.pressKey(stroke.key, modifiers: stroke.flags)
        #expect(button.window?.firstResponder === button)
        #expect(field.stringValue == "zz")
        #expect(button.events.map(\.type) == [.keyUp])
        #expect(button.events.first?.keyCode == 48)
        #expect(button.events.first?.modifierFlags.contains(.shift) == (stroke != .tab))
        try host.checkIsolation()
    }

    enum Shortcut: CaseIterable {
        case host, element, hostOption, elementOption
    }

    @Test(arguments: Shortcut.allCases, Stroke.allCases)
    func shortcutResponsesRemainDistinct(route: Shortcut, stroke: Stroke) throws {
        let option = route == .hostOption || route == .elementOption
        let flags = option ? stroke.flags.union(.option) : stroke.flags
        let button = TabReceipt(title: "Add task", target: nil, action: nil)
        let host = try AppKitHost(button)
        defer { host.close() }
        try #require(button.window?.makeFirstResponder(button) == true)
        if route == .host || route == .hostOption {
            #expect(try host.performKeyEquivalent(stroke.key, modifiers: flags))
        } else {
            let add = try host.byRole(.button, name: "Add task").exactlyOne()
            #expect(try add.performKeyEquivalent(stroke.key, modifiers: flags))
        }
        #expect(button.events.map(\.type) == [.keyDown])
        #expect(button.events.first?.keyCode == 48)
        #expect(button.events.first?.modifierFlags.contains(.shift) == (stroke != .tab))
        #expect(button.events.first?.modifierFlags.contains(.option) == option)
        #expect(button.shortcuts == 1)
        try host.checkIsolation()
    }

    @Test func ordinaryTypingStillReachesTheFocusedButton() throws {
        let button = TabReceipt(title: "Add task", target: nil, action: nil)
        let host = try AppKitHost(button)
        defer { host.close() }
        try #require(button.window?.makeFirstResponder(button) == true)
        try host.typePrintableASCII("x")
        #expect(button.events.map(\.type) == [.keyDown, .keyUp])
        #expect(button.events.first?.characters == "x")
        try host.checkIsolation()
    }

    @Test func aDisabledButtonRetainsItsExistingError() throws {
        let button = TabReceipt(title: "Add task", target: nil, action: nil)
        let host = try AppKitHost(button)
        defer { host.close() }
        button.isEnabled = false
        try #require(button.window?.makeFirstResponder(button) == true)
        expectFailure(.disabled) { try host.pressKey(.tab) }
        #expect(button.events.isEmpty)
        try host.checkIsolation()
    }

    @Test func aForeignTargetRetainsItsExistingError() throws {
        let foreign = TabTarget()
        let other = try AppKitHost(foreign)
        defer { other.close() }
        let button = TabReceipt(title: "Add task", target: foreign, action: #selector(TabTarget.submit))
        let host = try AppKitHost(button)
        defer { host.close() }
        try #require(button.window?.makeFirstResponder(button) == true)
        expectFailure(.isolation) { try host.pressKey(.tab) }
        #expect(button.events.isEmpty)
        #expect(foreign.count == 0)
        try host.checkIsolation()
        try other.checkIsolation()
    }
}

// Make a real button reachable independently of the desktop keyboard setting.
// Record calls without letting a custom handler or AppKit route input onward.
private final class TabReceipt: NSButton {
    var events: [NSEvent] = []
    var shortcuts = 0
    override var acceptsFirstResponder: Bool { true }
    override var canBecomeKeyView: Bool { true }
    override func keyDown(with event: NSEvent) { events.append(event) }
    override func keyUp(with event: NSEvent) { events.append(event) }
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        shortcuts += 1
        events.append(event)
        return true
    }
}

private final class TabTarget: NSView {
    var count = 0
    @objc func submit(_ sender: NSButton) { count += 1 }
}
