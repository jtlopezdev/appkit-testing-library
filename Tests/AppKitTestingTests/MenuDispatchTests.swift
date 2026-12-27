// SPDX-FileCopyrightText: 2026 AppKitTesting contributors
// SPDX-License-Identifier: MPL-2.0

import AppKit
import AppKitTesting
import Testing

@MainActor
struct MenuDispatchTests {
    @Test func temporarilyCorrectingTheSpellingCannotProveTheOriginalBinding() throws {
        let f = try MenuFixture()
        defer { f.close() }
        f.item.keyEquivalent = "s"
        f.item.keyEquivalentModifierMask = [.command, .shift]
        f.menu.substituteCase = true
        let failure = #expect(throws: AppKitTestError.self) {
            try f.panel.verify(
                .init("S", keyCode: 1, modifiers: [.command, .shift]), item: f.item, target: f
            ) {
                f.calls == 1
            }
        }
        #expect(failure?.reason == .rejected)
        #expect(f.item.keyEquivalent == "s" && f.calls == 1 && f.menu.offers == 1)
    }

    @Test func anExplicitShiftOnALowercaseItemCanStealAnUnshiftedOffer() throws {
        let root = ProbedMenu()
        let f = try MenuFixture(root: root)
        defer { f.close() }
        let competing = f.menu.insertItem(
            withTitle: "Shifted", action: #selector(MenuFixture.other), keyEquivalent: "f", at: 0)
        competing.target = f
        competing.keyEquivalentModifierMask = [.command, .shift]
        #expect(throws: PreparedWindow.Failure.invalidBinding) {
            try f.panel.verify(f.find, in: root, item: f.item, target: f) { f.calls == 1 }
        }
        #expect(root.offers == 0 && f.menu.offers == 0)
        #expect(f.wrongAction == 0 && f.calls == 0)
    }

    @Test func aDifferentCaseAfterDispatchCanChangeTheNextNativeMatch() throws {
        let f = try MenuFixture()
        defer { f.close() }
        f.item.keyEquivalent = "S"
        f.item.keyEquivalentModifierMask = [.shift, .command]
        #expect(throws: PreparedWindow.Failure.invalidBinding) {
            try f.panel.verify(
                .init("S", keyCode: 1, modifiers: [.command, .shift]), item: f.item, target: f
            ) {
                f.item.keyEquivalent = "s"
                return f.calls == 1
            }
        }
        #expect(f.calls == 1 && f.menu.offers == 1)
    }

    @Test func anUnshiftedEventCannotCarryAnUppercaseBaseKey() throws {
        let f = try MenuFixture()
        defer { f.close() }
        let shifted = f.menu.addItem(
            withTitle: "Previous", action: #selector(MenuFixture.other), keyEquivalent: "F")
        shifted.target = f
        #expect(throws: PreparedWindow.Failure.invalidEvent) {
            try f.panel.verify(.init("F", keyCode: 3), item: f.item, target: f) { f.calls == 1 }
        }
        #expect(f.menu.offers == 0 && f.calls == 0 && f.wrongAction == 0)
    }

    @Test(arguments: [true, false])
    func theSameItemCannotBorrowATargetOrSelectorDuringDispatch(changeTarget: Bool) throws {
        let f = try MenuFixture()
        defer { f.close() }
        let other = Substitute()
        f.menu.substitute = other
        f.menu.changeTarget = changeTarget
        expectFailure(.rejected) {
            try f.panel.verify(f.find, in: f.root, item: f.item, target: f) {
                f.calls + other.calls + f.wrongAction == 1
            }
        }
        #expect(f.menu.offers == 1 && f.calls == 0)
        #expect(other.calls == (changeTarget ? 1 : 0))
        #expect(f.wrongAction == (changeTarget ? 0 : 1))
        #expect(f.item.target === f && f.item.action == #selector(MenuFixture.receive))
    }

    @Test func arrowMetadataCannotHideACompetingBinding() throws {
        let root = ProbedMenu()
        let f = try MenuFixture(root: root)
        defer { f.close() }
        f.item.keyEquivalent = "\u{F700}"
        let duplicate = root.addItem(
            withTitle: "Other", action: #selector(MenuFixture.receive), keyEquivalent: "\u{F700}")
        duplicate.target = f
        duplicate.keyEquivalentModifierMask = [.command, .function, .numericPad]
        #expect(throws: PreparedWindow.Failure.invalidBinding) {
            try f.panel.verify(.init(commandArrow: .upArrow), in: root, item: f.item, target: f) { true }
        }
        #expect(root.offers == 0 && f.calls == 0)
    }

    @Test func theNextMenuBuildCanReuseALazySiblingSubmenuImmediately() throws {
        let shared = NSMenu(title: "Fonts")
        let f = try MenuFixture()
        defer { f.close() }
        func useMenu() throws {
            let root = NSMenu()
            let view = NSMenu()
            root.addItem(withTitle: "View", action: nil, keyEquivalent: "").submenu = view
            view.addItem(withTitle: "Fonts", action: nil, keyEquivalent: "").submenu = shared
            let edit = NSMenu()
            root.addItem(withTitle: "Edit", action: nil, keyEquivalent: "").submenu = edit
            f.addFind(to: edit)
            let item = try #require(edit.items.first)
            try f.panel.verify(f.find, item: item, target: f) { f.calls == 1 }
        }
        try useMenu()
        // Setting a new supermenu while the first one is alive raises an
        // Objective-C exception, which cannot be caught as a Swift error.
        #expect(shared.supermenu == nil)
    }

    @Test func aSiblingBindingMustStopTheOfferEvenWhenItHasTheSameEffect() throws {
        let f = try MenuFixture()
        defer { f.close() }
        let other = NSMenu()
        f.root.addItem(withTitle: "Window", action: nil, keyEquivalent: "").submenu = other
        f.addFind(to: other)
        #expect(throws: PreparedWindow.Failure.invalidBinding) { try f.verify() }
        #expect(f.calls == 0)
    }

    @Test func aHiddenAncestorCannotSupplyAnExplicitBinding() throws {
        let f = try MenuFixture()
        defer { f.close() }
        f.parent.isHidden = true
        #expect(throws: PreparedWindow.Failure.invalidBinding) { try f.verify() }
        #expect(f.calls == 0)
    }

    @Test func reparentingTheMenuDuringDeliveryInvalidatesTheResult() throws {
        let f = try MenuFixture()
        defer { f.close() }
        let replacement = NSMenu()
        f.onFind = {
            f.parent.submenu = nil
            replacement.addItem(withTitle: "Edit", action: nil, keyEquivalent: "").submenu = f.menu
        }
        defer { f.onFind = nil }
        #expect(throws: PreparedWindow.Failure.invalidBinding) { try f.verify() }
        #expect(f.calls == 1)
    }

    @Test(arguments: [MenuBehavior.swallow, .redirect, .duplicate])
    func handledAndCorrectEffectDoNotEstablishDispatch(_ behavior: MenuBehavior) throws {
        let f = try MenuFixture()
        defer { f.close() }
        f.menu.behavior = behavior
        let error = #expect(throws: AppKitTestError.self) {
            try f.panel.verify(f.find, item: f.item, target: f) { true }
        }
        #expect(error?.reason == .rejected)
        #expect(f.menu.offers == 1)
        #expect(f.calls == behavior.deliveries)
    }

    @Test func aChangedBindingDuringTheEffectCheckInvalidatesTheResult() throws {
        let f = try MenuFixture()
        defer { f.close() }
        #expect(throws: PreparedWindow.Failure.invalidBinding) {
            try f.panel.verify(f.find, item: f.item, target: f) {
                f.item.isEnabled = false
                return f.calls == 1
            }
        }
        #expect(f.calls == 1)
    }

    @Test func shiftedLetterHasTheRecordedCommandEventCharacters() throws {
        let f = try MenuFixture()
        defer { f.close() }
        f.item.keyEquivalent = "G"
        try f.panel.verify(.init("G", keyCode: 5, modifiers: [.command, .shift]), item: f.item, target: f) {
            f.calls == 1
        }
        #expect(f.menu.received?.characters == "g")
        #expect(f.menu.received?.charactersIgnoringModifiers == "G")
        #expect(f.menu.received?.window === f.window)
    }

    @Test func theRootCanDeclineWithoutTheSubmenuGettingAnotherOffer() throws {
        let root = ProbedMenu()
        let f = try MenuFixture(root: root)
        defer { f.close() }
        root.behavior = .decline
        var observations = 0
        #expect(throws: PreparedWindow.Failure.effectMissing(handled: false)) {
            try f.panel.verify(f.find, in: root, item: f.item, target: f) {
                observations += 1
                return f.calls == 1
            }
        }
        #expect(root.offers == 1 && observations == 1)
        #expect(f.calls == 0)
    }

    @Test func aRootSwallowingTheShortcutCannotPassByReturningTrue() throws {
        let root = ProbedMenu()
        let f = try MenuFixture(root: root)
        defer { f.close() }
        root.behavior = .swallow
        expectFailure(.rejected) {
            try f.panel.verify(f.find, in: root, item: f.item, target: f) { true }
        }
        #expect(root.offers == 1 && f.calls == 0)
    }

    @Test func requireAnActualDetachedRootAndRejectAnotherMenuDuringDispatch() throws {
        let root = ProbedMenu()
        let f = try MenuFixture(root: root)
        defer { f.close() }
        for wrong in [NSMenu(), f.menu] {
            #expect(throws: PreparedWindow.Failure.invalidBinding) {
                try f.panel.verify(f.find, in: wrong, item: f.item, target: f) { true }
            }
        }
        #expect(root.offers == 0 && f.calls == 0)
        let sibling = NSMenu()
        root.addItem(withTitle: "Other", action: nil, keyEquivalent: "").submenu = sibling
        sibling.addItem(withTitle: "Extra", action: #selector(MenuFixture.receive), keyEquivalent: "x")
            .target = f
        f.onFind = {
            if f.calls == 1 { sibling.performActionForItem(at: 0) }
        }
        defer { f.onFind = nil }
        expectFailure(.rejected) {
            try f.panel.verify(f.find, in: root, item: f.item, target: f) { f.calls > 0 }
        }
        #expect(root.offers == 1 && f.calls == 2)
    }

    @Test(arguments: [true, false], [true, false])
    func arrowBindingsUseTheHostFlagsAndTheOriginalWindow(pad: Bool, shift: Bool) throws {
        let root = ProbedMenu()
        let f = try MenuFixture(root: root)
        defer { f.close() }
        f.panel.host.arrowKeysIncludeNumericPad = pad
        f.item.keyEquivalent = "\u{F700}"
        f.item.keyEquivalentModifierMask = shift ? [.shift, .command] : .command
        try f.panel.verify(
            .init(commandArrow: .upArrow, extendingSelection: shift), in: root, item: f.item, target: f
        ) { f.calls == 1 }
        try #require(root.offers == 1)
        let event = try #require(root.received)
        #expect(event.keyCode == 126 && event.window === f.window)
        #expect(event.charactersIgnoringModifiers == "\u{F700}" && event.characters == "\u{F700}")
        var expected: NSEvent.ModifierFlags = [.function, .command]
        if shift { expected.insert(.shift) }
        if pad { expected.insert(.numericPad) }
        #expect(event.modifierFlags.intersection(.deviceIndependentFlagsMask) == expected)
        #expect(throws: PreparedWindow.Failure.invalidEvent) {
            _ = try PreparedWindow.Shortcut(commandArrow: .tab)
        }
    }
}

enum MenuBehavior: Sendable {
    case normal, swallow, decline, redirect, duplicate

    var deliveries: Int {
        switch self {
        case .normal, .redirect: 1
        case .swallow, .decline: 0
        case .duplicate: 2
        }
    }
}

private final class Substitute: NSObject {
    var calls = 0
    @objc func receive(_ sender: NSMenuItem) { calls += 1 }
}

private final class ProbedMenu: NSMenu {
    var substituteCase = false
    var substitute: Substitute?
    var changeTarget = false
    var behavior = MenuBehavior.normal
    var offers = 0
    var received: NSEvent?

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        offers += 1
        received = event
        if substituteCase, let item = items.first {
            let key = item.keyEquivalent
            item.keyEquivalent = key.uppercased()
            defer { item.keyEquivalent = key }
            return super.performKeyEquivalent(with: event)
        }
        if let substitute, let item = items.first {
            let target = item.target
            let action = item.action
            defer {
                item.target = target
                item.action = action
            }
            if changeTarget { item.target = substitute } else { item.action = #selector(MenuFixture.other) }
            return super.performKeyEquivalent(with: event)
        }
        switch behavior {
        case .normal: return super.performKeyEquivalent(with: event)
        case .swallow: return true
        case .decline: return false
        case .redirect: performActionForItem(at: 1)
        case .duplicate:
            performActionForItem(at: 0)
            performActionForItem(at: 0)
        }
        return true
    }
}

@MainActor
private final class MenuFixture: NSObject {
    let window = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 300, height: 120), styleMask: .titled,
        backing: .buffered, defer: false)
    let panel: PreparedWindow
    let root: NSMenu
    let menu = ProbedMenu()
    let parent = NSMenuItem(title: "Edit", action: nil, keyEquivalent: "")
    let find = PreparedWindow.Shortcut("f", keyCode: 3)
    let item = NSMenuItem(title: "Find", action: #selector(receive), keyEquivalent: "f")
    var calls = 0
    var onFind: (() -> Void)?
    var wrongAction = 0

    @objc func other(_ sender: NSMenuItem) { wrongAction += 1 }

    init(root: NSMenu = NSMenu()) throws {
        self.root = root
        window.isReleasedWhenClosed = false
        panel = try PreparedWindow(window)
        super.init()
        item.target = self
        menu.addItem(item)
        menu.addItem(withTitle: "Other", action: #selector(receive), keyEquivalent: "j").target = self
        parent.submenu = menu
        root.addItem(parent)
    }

    func addFind(to menu: NSMenu) {
        menu.addItem(withTitle: "Other", action: #selector(receive), keyEquivalent: "f").target = self
    }

    @objc func receive(_ sender: NSMenuItem) {
        calls += 1
        onFind?()
    }

    func verify() throws {
        try panel.verify(find, item: item, target: self) { self.calls == 1 }
    }

    func close() {
        panel.host.close()
        window.close()
    }
}
