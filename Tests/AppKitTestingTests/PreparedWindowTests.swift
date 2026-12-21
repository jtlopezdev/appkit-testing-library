// SPDX-FileCopyrightText: 2026 AppKitTesting contributors
// SPDX-License-Identifier: MPL-2.0

import AppKit
import AppKitTesting
import Testing

@MainActor
struct PreparedWindowTests {
    @Test func readOnlyScrollPreservesTextAndRejectsEditing() throws {
        let scroll = NSTextView.scrollableTextView()
        let view = try #require(scroll.documentView as? NSTextView)
        view.isEditable = false
        view.isRichText = false
        view.string = String(repeating: "document 🐇\n", count: 80)
        let window = fixture(scroll)
        defer { window.close() }
        let scope = try PreparedWindow(window)
        defer { scope.host.close() }
        try scope.focusForReading(view)
        let end = try scope.navigate(.end, in: view)
        #expect(end.visible.minY > 0)
        #expect(end.visible.maxY >= end.document.maxY - 1)
        let start = try scope.navigate(.beginning, in: view)
        #expect(start.visible.minY == 0)
        #expect(view.string == String(repeating: "document 🐇\n", count: 80))
        #expect(throws: AppKitTestError.self) { try scope.host.insertText("x") }
        view.isEditable = true
        #expect(throws: PreparedWindow.Failure.self) { try scope.navigate(.end, in: view) }
    }

    @Test func readOnlyRequiresSelectableDocumentInOriginalWindow() throws {
        let other = NSTextView()
        let window = fixture(NSView())
        defer { window.close() }
        let scope = try PreparedWindow(window)
        defer { scope.host.close() }
        other.isRichText = false
        other.isEditable = false
        #expect(throws: PreparedWindow.Failure.self) { try scope.focusForReading(other) }
        window.contentView?.addSubview(other)
        other.isSelectable = false
        #expect(throws: PreparedWindow.Failure.self) { try scope.focusForReading(other) }
        scope.host.close()
        #expect(throws: AppKitTestError.self) { try scope.focusForReading(other) }
    }

    @Test func alertOrderAndBindingsSurviveInspection() throws {
        let alert = NSAlert()
        alert.messageText = "Discard changes?"
        alert.addButton(withTitle: "Cancel").keyEquivalent = "\u{1b}"
        alert.addButton(withTitle: "Discard").hasDestructiveAction = true
        alert.layout()
        let scope = try PreparedWindow(alert.window)
        defer { scope.host.close() }
        let buttons = try scope.buttons(in: alert)
        #expect(buttons.map(\.title) == ["Cancel", "Discard"])
        #expect(buttons[0].key == "\u{1b}")
        #expect(buttons[1].destructive)
        #expect(buttons.allSatisfy { $0.enabled })
        #expect(!alert.window.isVisible)
    }

    @Test func explicitMenuRequiresTheEffectAndNeverRetries() throws {
        let window = fixture(NSView())
        defer { window.close() }
        let scope = try PreparedWindow(window)
        defer { scope.host.close() }
        let menu = NSMenu()
        let counter = ShortcutCounter()
        let item = menu.addItem(
            withTitle: "Find", action: #selector(ShortcutCounter.run), keyEquivalent: "f")
        let shortcut = PreparedWindow.Shortcut("f", keyCode: 3)
        #expect(throws: PreparedWindow.Failure.self) {
            try scope.verify(shortcut, item: item, target: counter) { true }
        }
        item.target = counter
        try scope.verify(shortcut, item: item, target: counter) { counter.calls == 1 }
        #expect(throws: PreparedWindow.Failure.effectMissing(handled: true)) {
            try scope.verify(shortcut, item: item, target: counter) { false }
        }
        #expect(counter.calls == 2)
        item.keyEquivalent = "j"
        #expect(throws: PreparedWindow.Failure.self) {
            try scope.verify(shortcut, item: item, target: counter) { true }
        }
        #expect(counter.calls == 2)
    }

    @Test func windowShortcutChecksTheBoundButton() throws {
        let counter = ShortcutCounter()
        let button = NSButton(
            checkboxWithTitle: "Wrap", target: counter, action: #selector(ShortcutCounter.run))
        button.keyEquivalent = "l"
        button.keyEquivalentModifierMask = [.command, .option]
        let window = fixture(button)
        defer { window.close() }
        let scope = try PreparedWindow(window)
        defer { scope.host.close() }
        let shortcut = PreparedWindow.Shortcut(
            "l", keyCode: 37, modifiers: [.command, .option], characters: "¬")
        try scope.verify(shortcut, button: button) { button.state == .on && counter.calls == 1 }
        button.isEnabled = false
        #expect(throws: PreparedWindow.Failure.self) {
            try scope.verify(shortcut, button: button) { true }
        }
        #expect(counter.calls == 1)
    }

    @Test func duplicateBindingsAndOtherWindowsAreRefused() throws {
        let window = fixture(NSView())
        defer { window.close() }
        let scope = try PreparedWindow(window)
        defer { scope.host.close() }
        let menu = NSMenu()
        let counter = ShortcutCounter()
        for name in ["One", "Two"] {
            menu.addItem(
                withTitle: name, action: #selector(ShortcutCounter.run), keyEquivalent: "f"
            ).target = counter
        }
        let item = try #require(menu.items.first)
        #expect(throws: PreparedWindow.Failure.invalidBinding) {
            try scope.verify(.init("f", keyCode: 3), item: item, target: counter) { true }
        }
        #expect(counter.calls == 0)
        let alert = NSAlert()
        #expect(throws: PreparedWindow.Failure.outsideWindow) { try scope.buttons(in: alert) }
    }

    @Test func snapshotTracksTheDefaultAndRejectsDetachedButtons() throws {
        let button = NSButton(title: "Done", target: nil, action: nil)
        let window = fixture(NSView())
        defer { window.close() }
        window.contentView?.addSubview(button)
        window.defaultButtonCell = button.cell as? NSButtonCell
        let scope = try PreparedWindow(window)
        defer { scope.host.close() }
        #expect(try scope.snapshot(of: button).isDefault)
        button.removeFromSuperview()
        #expect(throws: PreparedWindow.Failure.outsideWindow) { try scope.snapshot(of: button) }
    }

    @Test func aCallbackCannotSilentlyReplaceTheScrollDocument() throws {
        let scroll = NSTextView.scrollableTextView()
        let view = try #require(scroll.documentView as? NSTextView)
        view.isEditable = false
        view.isRichText = false
        view.string = String(repeating: "one two three\n", count: 80)
        let window = fixture(scroll)
        defer { window.close() }
        let scope = try PreparedWindow(window)
        defer { scope.host.close() }
        try scope.focusForReading(view)
        let delegate = EditingDelegate()
        view.delegate = delegate
        #expect(throws: PreparedWindow.Failure.documentChanged) {
            try scope.navigate(.end, in: view)
        }
        #expect(view.string == "changed")
    }

    @Test func aShortcutCannotMoveItsButtonOutsideTheWindow() throws {
        let counter = ShortcutCounter()
        let button = NSButton(
            title: "Find", target: counter, action: #selector(ShortcutCounter.run))
        button.keyEquivalent = "f"
        button.keyEquivalentModifierMask = [.command]
        let window = fixture(NSView())
        defer { window.close() }
        window.contentView?.addSubview(button)
        let scope = try PreparedWindow(window)
        defer { scope.host.close() }
        counter.change = { [weak button] in button?.removeFromSuperview() }
        #expect(throws: PreparedWindow.Failure.outsideWindow) {
            try scope.verify(.init("f", keyCode: 3), button: button) { true }
        }
        #expect(counter.calls == 1)
    }

    private func fixture(_ view: NSView) -> NSWindow {
        let frame = NSRect(x: 0, y: 0, width: 300, height: 140)
        let window = NSWindow(
            contentRect: frame, styleMask: .titled, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = view
        view.layoutSubtreeIfNeeded()
        return window
    }
}

@MainActor
private final class ShortcutCounter: NSObject {
    var calls = 0
    var change: (() -> Void)?
    @objc func run(_ sender: Any?) {
        calls += 1
        change?()
    }
}

@MainActor
private final class EditingDelegate: NSObject, NSTextViewDelegate {
    func textView(_ textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        textView.string = "changed"
        return true
    }
}
