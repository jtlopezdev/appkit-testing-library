// SPDX-FileCopyrightText: 2026 AppKitTesting contributors
// SPDX-License-Identifier: MIT-0

import AppKit
import AppKitTesting
import Tags
import Testing

@Test @MainActor
func editingRequestsAnUpdateBeforeWeSampleTheNewColor() throws {
    let root = NSView()
    let badge = TagStatus(frame: NSRect(x: 220, y: 32, width: 24, height: 24))
    badge.wantsLayer = true
    badge.setAccessibilityElement(true)
    badge.setAccessibilityRole(.image)
    badge.setAccessibilityLabel("Availability")
    let field = NSTextField(frame: NSRect(x: 20, y: 28, width: 180, height: 30))
    field.setAccessibilityLabel("Tag")
    field.delegate = badge
    root.addSubview(field)
    root.addSubview(badge)
    let host = try AppKitHost(root)
    defer { host.close() }
    let tag = try host.byRole(.textField, name: "Tag").exactlyOne()
    try tag.focus()
    let status = try host.byRole(.image, name: "Availability").exactlyOne()
    let before = try status.sampleDrawing()
    #expect(before.allSatisfy { $0.alpha == 1 && $0.blue < 0.1 })
    let pending = try host.observeLayerInvalidation(of: [status]) {
        try tag.typePrintableASCII("ui")
    }
    #expect(pending == [true])
    #expect(try host.byRole(.textField, name: "Tag").read().value == "ui")
    let after = try status.sampleDrawing()
    #expect(after.allSatisfy { $0.alpha == 1 && $0.blue - $0.red > 0.5 })
    #expect(badge.available)
}

@Test @MainActor
func theEditorLeavesCommandSAvailableForTheMenu() throws {
    let host = try AppKitHost(TagEditor())
    defer { host.close() }
    let tag = try host.byRole(.textField, name: "Tag").exactlyOne()
    try tag.focus()
    try tag.typePrintableASCII("ui")
    try tag.verifyWindowDeclines(command: "s") {
        try host.byRole(.textField, name: "Tag").read().value == "ui"
    }
    try tag.typePrintableASCII("x")
    #expect(try host.byRole(.textField, name: "Tag").read().value == "uix")
}

@Test @MainActor
func aShortcutCounterAloneCannotProveConsumption() throws {
    let editor = TagEditor()
    let counter = CommandCounter(frame: NSRect(x: 20, y: 10, width: 80, height: 20))
    editor.view.addSubview(counter)
    let host = try AppKitHost(editor)
    defer { host.close() }
    let tag = try host.byRole(.textField, name: "Tag").exactlyOne()
    try tag.focus()
    try tag.typePrintableASCII("ui")
    let handled = try tag.performFocusedWindowKeyEquivalent(command: "k")
    #expect(handled && counter.offers == 1)
    #expect(try host.byRole(.textField, name: "Tag").read().value == "ui")
}

private final class CommandCounter: NSView {
    private(set) var offers = 0
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard event.modifierFlags.contains(.command), event.charactersIgnoringModifiers == "k" else {
            return super.performKeyEquivalent(with: event)
        }
        offers += 1
        return true
    }
}

private final class TagStatus: NSView, NSTextFieldDelegate {
    private(set) var available = false

    func controlTextDidChange(_ note: Notification) {
        guard let field = note.object as? NSTextField else { return }
        available = field.stringValue.count >= 2
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        (available ? NSColor.blue : NSColor.black).setFill()
        bounds.fill()
    }
}
