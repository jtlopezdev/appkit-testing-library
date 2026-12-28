// SPDX-FileCopyrightText: 2026 AppKitTesting contributors
// SPDX-License-Identifier: MIT-0

import AppKit
import AppKitTesting
import Testing

enum FlagShortcut: CaseIterable { case button, item, menu, shiftedMenu, menuArrow }

@Test(arguments: FlagShortcut.allCases)
@MainActor
func flaggingATagUpdatesTheNameAndPaintsTheBadge(_ route: FlagShortcut) throws {
    let window = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 260, height: 100),
        styleMask: .titled, backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    defer { window.close() }
    let badge = TagBadge(frame: NSRect(x: 20, y: 40, width: 20, height: 20))
    badge.setAccessibilityElement(true)
    badge.setAccessibilityRole(.image)
    badge.setAccessibilityLabel("Unflagged")
    window.contentView?.addSubview(badge)
    let button = NSButton(title: "Flag tag", target: badge, action: #selector(TagBadge.flag))
    button.frame = NSRect(x: 60, y: 32, width: 140, height: 32)
    if route == .button {
        button.keyEquivalent = "k"
        button.keyEquivalentModifierMask = .command
    }
    window.contentView?.addSubview(button)
    let prepared = try PreparedWindow(window)
    let host = prepared.host
    defer { host.close() }
    let before = try host.byRole(.image, name: "Unflagged").exactlyOne().sampleDrawing(radius: 2)
    #expect(before.allSatisfy { $0.alpha == 1 && $0.blue < 0.1 })
    #expect(badge.actions == 0)

    switch route {
    case .button:
        let flag = try host.button("Flag tag")
        #expect(try flag.performWindowKeyEquivalent(command: "k"))
    case .item:
        let tags = NSMenu()
        let item = tags.addItem(withTitle: "Flag tag", action: #selector(TagBadge.flag), keyEquivalent: "")
        item.target = badge
        let command = try prepared.menuItem(item, in: tags, target: badge)
        try #require(command.enabled && !command.hidden)
        try command.activate { badge.actions == 1 }
    case .menu, .shiftedMenu, .menuArrow:
        let root = NSMenu()
        let tags = NSMenu()
        root.addItem(withTitle: "Tags", action: nil, keyEquivalent: "").submenu = tags
        // Spell a shifted letter in uppercase on the item itself.
        let key = route == .menuArrow ? "\u{F700}" : (route == .shiftedMenu ? "K" : "k")
        let item = tags.addItem(withTitle: "Flag tag", action: #selector(TagBadge.flag), keyEquivalent: key)
        item.keyEquivalentModifierMask = route == .shiftedMenu ? [.command, .shift] : .command
        item.target = badge
        let shortcut: PreparedWindow.Shortcut =
            route == .menuArrow
            ? try .init(commandArrow: .upArrow)
            : .init(key, keyCode: 40, modifiers: route == .shiftedMenu ? [.command, .shift] : .command)
        try prepared.verify(shortcut, in: root, item: item, target: badge) { badge.actions == 1 }
    }

    #expect(badge.actions == 1)
    let after = try host.byRole(.image, name: "Flagged").exactlyOne().sampleDrawing(radius: 2)
    #expect(after.count == 25)
    #expect(after.allSatisfy { $0.alpha == 1 && $0.blue - $0.red > 0.5 })
    try host.checkIsolation()
}

private final class TagBadge: NSView {
    private(set) var actions = 0

    @objc func flag(_ sender: Any) {
        actions += 1
        setAccessibilityLabel("Flagged")
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        (actions > 0 ? NSColor.blue : NSColor.black).setFill()
        bounds.fill()
    }
}
