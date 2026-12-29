// SPDX-FileCopyrightText: 2026 AppKitTesting contributors
// SPDX-License-Identifier: MPL-2.0

import AppKit
import AppKitTesting
import Testing

@MainActor
struct DetachedMenuTests {
    @Test func noShortcutValidatesJustTheRequestedItemAndDispatchesOnce() throws {
        let f = try CommandFixture()
        defer { f.close() }
        let sibling = f.menu.addItem(
            withTitle: "Other", action: #selector(CommandFixture.toggle), keyEquivalent: "")
        sibling.target = f
        let command = try f.inspect()
        #expect(command.enabled && !command.hidden && command.state == .off && command.title == "Record")
        try command.activate { f.calls == 1 }
        #expect(try f.inspect().state == .on)
        #expect(command.state == .off && f.otherValidations == 0)
        #expect(throws: AppKitTestError.self) { try command.activate { true } }
        #expect(f.calls == 1)
    }

    @Test func disabledAndHiddenCommandsRemainInspectable() throws {
        let f = try CommandFixture()
        defer { f.close() }
        f.allowed = false
        let disabled = try f.inspect()
        #expect(!disabled.enabled)
        f.allowed = true
        #expect(throws: PreparedWindow.Failure.invalidBinding) { try disabled.activate { true } }
        f.item.isHidden = true
        let hidden = try f.inspect()
        #expect(hidden.hidden)
        #expect(throws: PreparedWindow.Failure.invalidBinding) { try hidden.activate { true } }
        #expect(f.calls == 0)
    }

    @Test func replacementAndRevocationAfterLookupCannotDispatch() throws {
        let f = try CommandFixture()
        defer { f.close() }
        let stale = try f.inspect()
        f.allowed = false
        #expect(throws: PreparedWindow.Failure.invalidBinding) { try stale.activate { true } }
        f.allowed = true
        let moved = try f.inspect()
        f.menu.removeItem(f.item)
        f.root.addItem(f.item)
        #expect(throws: PreparedWindow.Failure.invalidBinding) { try moved.activate { true } }
        #expect(f.calls == 0)
    }

    @Test func rejectImplicitTargetsWrongRootsAndChangesDuringValidation() throws {
        let f = try CommandFixture()
        defer { f.close() }
        #expect(throws: PreparedWindow.Failure.invalidBinding) {
            try f.panel.menuItem(f.item, in: f.menu, target: f)
        }
        f.item.target = nil
        #expect(throws: PreparedWindow.Failure.invalidBinding) { try f.inspect() }
        f.item.target = f
        f.onValidation = { f.item.action = nil }
        defer { f.onValidation = nil }
        #expect(throws: PreparedWindow.Failure.invalidBinding) { try f.inspect() }
        #expect(f.calls == 0)
    }

    @Test func manualValidationHonorsDisabledItemsAndRejectsStaleTitles() throws {
        let f = try CommandFixture()
        defer { f.close() }
        f.menu.autoenablesItems = false
        f.onValidation = { Issue.record("Manual menus must skip automatic validation") }
        f.item.isEnabled = false
        #expect(try !f.inspect().enabled)
        f.item.isEnabled = true
        let original = try f.inspect()
        f.item.title = "Other"
        #expect(throws: PreparedWindow.Failure.invalidBinding) { try original.activate { true } }
        #expect(f.calls == 0)
    }

    @Test func brokenPathAfterEffectAndClosedOwnerAreRejected() throws {
        let f = try CommandFixture()
        defer { f.close() }
        let command = try f.inspect()
        #expect(throws: PreparedWindow.Failure.invalidBinding) {
            try command.activate {
                f.item.target = nil
                return f.calls == 1
            }
        }
        f.item.target = f
        let next = try f.inspect()
        f.panel.host.close()
        #expect(throws: AppKitTestError.self) { try next.activate { true } }
        #expect(f.calls == 1)
    }

    @Test func changingValidationModeCannotBypassRevocation() throws {
        let f = try CommandFixture()
        defer { f.close() }
        let command = try f.inspect()
        f.allowed = false
        f.menu.autoenablesItems = false
        #expect(throws: PreparedWindow.Failure.invalidBinding) { try command.activate { true } }
        #expect(f.calls == 0)
    }

    @Test func changingTheCommandArgumentInvalidatesTheOffer() throws {
        let f = try CommandFixture()
        defer { f.close() }
        let tagged = try f.inspect()
        f.item.tag = 1
        #expect(throws: PreparedWindow.Failure.invalidBinding) { try tagged.activate { true } }
        f.item.representedObject = NSObject()
        let original = try f.inspect()
        f.item.representedObject = NSObject()
        #expect(throws: PreparedWindow.Failure.invalidBinding) { try original.activate { true } }
        #expect(f.calls == 0)
    }

    @Test func aSwiftValueCanRemainTheCommandArgument() throws {
        enum Choice { case record }
        let f = try CommandFixture()
        defer { f.close() }
        f.item.representedObject = Choice.record
        try f.inspect().activate { f.calls == 1 }
    }

    @Test func effectFailureConsumesTheOffer() throws {
        let f = try CommandFixture()
        defer { f.close() }
        let command = try f.inspect()
        #expect(throws: PreparedWindow.Failure.effectMissing(handled: true)) {
            try command.activate { false }
        }
        #expect(throws: AppKitTestError.self) { try command.activate { true } }
        #expect(f.calls == 1)
    }
}

@MainActor
private final class CommandFixture: NSObject, NSMenuItemValidation {
    let root = NSMenu()
    let menu = NSMenu()
    let item = NSMenuItem(title: "Record", action: #selector(toggle), keyEquivalent: "")
    let window = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 120, height: 80), styleMask: .titled, backing: .buffered,
        defer: false)
    let panel: PreparedWindow
    var allowed = true
    var calls = 0
    var otherValidations = 0
    var onValidation: (() -> Void)?

    init(title: String = "Record") throws {
        window.isReleasedWhenClosed = false
        panel = try PreparedWindow(window)
        super.init()
        root.addItem(withTitle: "Tools", action: nil, keyEquivalent: "").submenu = menu
        item.title = title
        menu.addItem(item)
        item.target = self
    }

    func inspect() throws -> PreparedWindow.MenuItem {
        try panel.menuItem(item, in: root, target: self)
    }

    func validateMenuItem(_ candidate: NSMenuItem) -> Bool {
        if candidate !== item { otherValidations += 1 }
        candidate.state = calls == 0 ? .off : .on
        onValidation?()
        return allowed
    }

    @objc func toggle(_ sender: NSMenuItem) {
        if sender === item { calls += 1 }
    }

    func close() {
        panel.host.close()
        window.close()
    }
}
