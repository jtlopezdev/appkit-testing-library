// SPDX-FileCopyrightText: 2026 AppKitTesting contributors
// SPDX-License-Identifier: MPL-2.0

import AppKit
import AppKitTesting
import Testing

@testable import MoonRabbit

@MainActor
@Suite(.serialized)
struct ExportKeyStudy {
    private enum Spelling: String, CaseIterable { case original, upper, implicit, restored }
    private enum Input: String, CaseIterable {
        case plain, recorded, upper
        // Deliberately inconsistent events. Starting from plain Command-S,
        // change only the Shift bit, then only charactersIgnoringModifiers.
        case shiftOnly, keyOnly
    }

    @Test func bindings() async throws {
        for spelling in Spelling.allCases {
            for root in [true, false] {
                for input in Input.allCases {
                    try await offer(spelling, input, root: root)
                }
            }
        }
        // With no chooser injected, a hidden window cannot present a sheet.
        // Observe native validation and dispatch independently of that policy.
        for spelling in [Spelling.original, .upper] {
            for input in [Input.plain, .recorded] {
                try await offer(spelling, input, root: true, chooser: false)
            }
        }
        for challenge in Challenge.allCases { try await compete(challenge) }
    }

    private func offer(_ spelling: Spelling, _ input: Input, root: Bool, chooser: Bool = true) async throws {
        let fixture = try HostedTerminal()
        defer { fixture.close() }
        let right = try await fixture.split()
        let app = fixture.application
        let window = try #require(fixture.window as? TerminalWindow)
        let watch = try right.element.watchFocus { right.terminal.fileSession }
        let prior = window.onFirstResponderChanged
        window.onFirstResponderChanged = { [weak watch] responder in
            watch?.sample()
            prior?(responder)
        }
        defer { window.onFirstResponderChanged = prior }
        let requests = try ReplyQueue<Int, URL?>(in: fixture.host)
        let exports = app.scrollbackExports
        if chooser {
            exports.studyChooser = { owner, previous, reply in
                #expect(owner === window && previous == nil)
                #expect(throws: Never.self) { try watch.verify() }
                requests.capture(requests.requests.count, reply: reply)
            }
        }
        defer { exports.studyChooser = nil }
        let menu = try #require(app.makeMenu(windowMenu: app.makeWindowMenu()) as? TerminalMainMenu)
        defer { withExtendedLifetime(menu) {} }
        let file = try #require(menu.item(withTitle: "File")?.submenu)
        let item = try #require(file.item(withTitle: "Export Scrollback…"))
        let both: NSEvent.ModifierFlags = [.command, .shift]
        try #require(item.keyEquivalent == "s" && item.keyEquivalentModifierMask == both)
        try #require(
            item.target === app && item.action == #selector(TerminalApplicationDelegate.exportScrollback(_:)))
        try #require(menu !== NSApp.mainMenu && !window.canPresentSheet)
        if spelling == .upper || spelling == .implicit { item.keyEquivalent = "S" }
        if spelling == .implicit { item.keyEquivalentModifierMask = .command }
        let binding = item.keyEquivalent
        let mask = item.keyEquivalentModifierMask
        try #require(binding == (spelling == .upper || spelling == .implicit ? "S" : "s"))
        try #require(mask == (spelling == .implicit ? .command : both))
        let menus = try checkedTree(menu, binding: item)

        // A raw negative control is necessary. A verified offer to a shifted
        // item must never authorize a plain Command-S. Nothing is posted.
        let flags: NSEvent.ModifierFlags = input == .plain || input == .keyOnly ? .command : both
        let key = input == .plain || input == .shiftOnly ? "s" : "S"
        let event = try #require(
            NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: flags,
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                context: nil, characters: input == .upper ? "S" : "s",
                charactersIgnoringModifiers: key, isARepeat: false, keyCode: 1))
        try #require(event.window === window)
        let receipt = ExportReceipt(item: item, owner: app, file: file, menus: menus)
        defer { NotificationCenter.default.removeObserver(receipt) }
        try watch.verify()
        let handled = (root ? menu : file).performKeyEquivalent(with: event)
        try #require(menu.studyOffers == (root ? 1 : 0))
        try watch.verify()
        try #require(item.keyEquivalent == binding && item.keyEquivalentModifierMask == mask)
        try #require(item.target === app && item.menu === file)
        try #require(item.action == #selector(TerminalApplicationDelegate.exportScrollback(_:)))
        let after = try checkedTree(menu, binding: item)
        try #require(after.elementsEqual(menus, by: { $0 === $1 }))
        try #require(!window.canPresentSheet && window.attachedSheet == nil)
        let count = requests.requests.count
        if count == 1 { try requests.respond(to: 0, with: nil) }
        try #require(requests.pendingIndices.isEmpty && requests.requests.count == count)
        try watch.verify()
        try #require(try right.element.isFocused)
        try fixture.host.checkIsolation()
        let chars = try #require(event.characters?.utf16.first)
        let ignoring = try #require(event.charactersIgnoringModifiers?.utf16.first)
        try #require(
            event.characters?.utf16.count == 1 && event.charactersIgnoringModifiers?.utf16.count == 1)
        let bits = event.modifierFlags.intersection(.deviceIndependentFlagsMask).rawValue >> 16
        let signature = "\(event.keyCode)/\(bits)/\(chars)/\(ignoring)"
        let path = chooser ? (root ? "root" : "file") : "gated"
        let dispatch = receipt.events.isEmpty ? "-" : receipt.events
        let outcome = "handled=\(handled) dispatch=\(dispatch) requests=\(count)"
        print("ATL key \(spelling.rawValue) \(path) \(input.rawValue) \(signature) \(outcome)")
    }

    private func checkedTree(_ root: NSMenu, binding: NSMenuItem) throws -> [NSMenu] {
        var stack = [root]
        var menus: [NSMenu] = []
        var matches: [NSMenuItem] = []
        while let parent = stack.popLast() {
            try #require(!menus.contains { $0 === parent })
            menus.append(parent)
            for item in parent.items {
                if let submenu = item.submenu { stack.append(submenu) }
                if item.keyEquivalent.lowercased() == "s" { matches.append(item) }
            }
        }
        try #require(matches.count == 1 && matches.first === binding)
        return menus
    }

    private enum Challenge: String, CaseIterable {
        case native, collision, plain, shifted, badEvent, restored
    }

    // Insert a fixture-owned plain Command-S *after* the real Export item.
    // Count entries into the production root independently of action counts.
    private func compete(_ challenge: Challenge) async throws {
        let fixture = try HostedTerminal()
        defer { fixture.close() }
        let pane = try await fixture.split()
        let app = fixture.application
        let watch = try pane.element.watchFocus { pane.terminal.fileSession }
        let requests = try ReplyQueue<Int, URL?>(in: fixture.host)
        app.scrollbackExports.studyChooser = { window, previous, reply in
            #expect(window === fixture.window && previous == nil)
            #expect(throws: Never.self) { try watch.verify() }
            requests.capture(requests.requests.count, reply: reply)
        }
        defer { app.scrollbackExports.studyChooser = nil }
        let menu = try #require(app.makeMenu(windowMenu: app.makeWindowMenu()) as? TerminalMainMenu)
        let file = try #require(menu.item(withTitle: "File")?.submenu)
        let export = try #require(file.item(withTitle: "Export Scrollback…"))
        let both: NSEvent.ModifierFlags = [.command, .shift]
        try #require(menu !== NSApp.mainMenu && !fixture.window.canPresentSheet)
        try #require(export.keyEquivalent == "s" && export.keyEquivalentModifierMask == both)
        if [.plain, .shifted, .badEvent].contains(challenge) { export.keyEquivalent = "S" }
        let menus = try checkedTree(menu, binding: export)
        let save = SaveProbe()
        let item = file.addItem(
            withTitle: "Save Sample", action: #selector(SaveProbe.record), keyEquivalent: "s")
        item.target = save
        try #require(item.keyEquivalentModifierMask == .command)
        let result: String
        try watch.verify()
        if challenge == .native {
            let event = try #require(
                NSEvent.keyEvent(
                    with: .keyDown, location: .zero, modifierFlags: .command,
                    timestamp: ProcessInfo.processInfo.systemUptime,
                    windowNumber: fixture.window.windowNumber,
                    context: nil, characters: "s", charactersIgnoringModifiers: "s", isARepeat: false,
                    keyCode: 1))
            try #require(event.window === fixture.window)
            let receipt = ExportReceipt(item: export, owner: app, file: file, menus: menus)
            defer { NotificationCenter.default.removeObserver(receipt) }
            let handled = menu.performKeyEquivalent(with: event)
            result = "\(handled)-\(receipt.events)"
        } else if challenge == .shifted {
            try fixture.prepared.verify(
                .init("S", keyCode: 1, modifiers: both), in: menu, item: export, target: app
            ) {
                requests.pendingIndices == [0] && save.calls == 0
            }
            result = "verified"
        } else {
            let shortcut = PreparedWindow.Shortcut(challenge == .badEvent ? "S" : "s", keyCode: 1)
            do {
                try fixture.prepared.verify(shortcut, in: menu, item: item, target: save) {
                    save.calls == 1 && requests.requests.isEmpty
                }
                result = "verified"
            } catch PreparedWindow.Failure.invalidBinding {
                result = "invalidBinding"
            } catch PreparedWindow.Failure.invalidEvent {
                result = "invalidEvent"
            }
        }
        try watch.verify()
        if requests.pendingIndices == [0] { try requests.respond(to: 0, with: nil) }
        try #require(requests.pendingIndices.isEmpty && fixture.window.attachedSheet == nil)
        try watch.verify()
        try fixture.host.checkIsolation()
        let counts = "offers=\(menu.studyOffers) saves=\(save.calls) requests=\(requests.requests.count)"
        print("ATL competing \(challenge.rawValue) \(result) \(counts)")
    }
}

@MainActor
private final class SaveProbe: NSObject {
    private(set) var calls = 0
    @objc func record(_ sender: NSMenuItem) { calls += 1 }
}

@MainActor
private final class ExportReceipt: NSObject {
    let item: NSMenuItem
    let owner: TerminalApplicationDelegate
    let file: NSMenu
    let key: String
    let mask: NSEvent.ModifierFlags
    private(set) var events = ""

    init(item: NSMenuItem, owner: TerminalApplicationDelegate, file: NSMenu, menus: [NSMenu]) {
        self.item = item
        self.owner = owner
        self.file = file
        key = item.keyEquivalent
        mask = item.keyEquivalentModifierMask
        super.init()
        for menu in menus {
            for name in [NSMenu.willSendActionNotification, NSMenu.didSendActionNotification] {
                NotificationCenter.default.addObserver(
                    self, selector: #selector(record), name: name, object: menu)
            }
        }
    }

    @objc private func record(_ note: Notification) {
        #expect(note.object as? NSMenu === file && item.menu === file)
        #expect(note.userInfo?["MenuItem"] as? NSMenuItem === item && item.target === owner)
        #expect(item.action == #selector(TerminalApplicationDelegate.exportScrollback(_:)))
        #expect(item.keyEquivalent == key && item.keyEquivalentModifierMask == mask)
        events += note.name == NSMenu.willSendActionNotification ? "W" : "D"
    }
}
