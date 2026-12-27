// SPDX-FileCopyrightText: 2026 AppKitTesting contributors
// SPDX-License-Identifier: MPL-2.0

import AppKit
import AppKitTesting
import Testing

@MainActor
struct EditorSwapTests {
    @Test func theLastInsertionLookupCanReopenTheSameFieldWithANewEditor() throws {
        let field = NSTextField(string: "draft")
        field.setAccessibilityLabel("Title")
        field.frame = NSRect(x: 20, y: 20, width: 200, height: 26)
        let form = NSView()
        form.addSubview(field)
        let host = try AppKitHost(form)
        defer { host.close() }
        let window = try #require(form.window)
        let owner = EditorOwner()
        window.delegate = owner
        let first = owner.editor
        defer {
            first.afterIndex = nil
            window.delegate = nil
        }
        let source = try host.byRole(.textField, name: "Title").exactlyOne()
        try source.focus()
        try #require(field.currentEditor() === first && window.firstResponder === first)
        let next = LocalEditor()
        var previous: NSRange?
        var replacement: NSRange?
        // Reopen the same client during the second, confirming hit test.
        // Capture both native selections after AppKit completes the handoff.
        first.afterIndex = {
            first.afterIndex = {
                _ = window.makeFirstResponder(nil)
                owner.editor = next
                _ = window.makeFirstResponder(field)
                form.layoutSubtreeIfNeeded()
                previous = first.selectedRange()
                replacement = next.selectedRange()
                first.watch = true
                next.watch = true
            }
        }
        let message = expectFailure(.noFocus) { try source.placeCaretAtCenter() }
        first.watch = false
        next.watch = false
        #expect(message.contains("changed editors"))
        #expect(first.changes == 0 && next.changes == 0)
        #expect(first.selectedRange() == previous && next.selectedRange() == replacement)
        #expect(field.currentEditor() === next && window.firstResponder === next)
        #expect(field.stringValue == "draft" && next.string == "draft")
        #expect(try host.byRole(.textField, name: "Title").exactlyOne().isFocused)
        try host.checkIsolation()
    }

    @Test func aLastOwnershipCheckCanHandTheEditorToAnotherClient() throws {
        let first = CheckingField(string: "draft")
        let next = NSTextField(string: "target")
        let form = NSView()
        for (field, y) in [(first as NSTextField, 60), (next, 20)] {
            field.frame = NSRect(x: 20, y: y, width: 200, height: 26)
            field.setAccessibilityLabel(field.stringValue)
            form.addSubview(field)
        }
        let host = try AppKitHost(form)
        defer {
            first.transfer = nil
            host.close()
        }
        let window = try #require(form.window)
        let source = try host.byRole(.textField, name: "draft").exactlyOne()
        try source.focus()
        let editor = try #require(first.currentEditor() as? NSTextView)
        try #require(window.firstResponder === editor)
        let local = NSRange(location: 1, length: 2)
        first.transfer = {
            _ = window.makeFirstResponder(next)
            form.layoutSubtreeIfNeeded()
            // Give the new client a selection distinct from Select All.
            editor.setSelectedRange(local)
        }
        let message = expectFailure(.noFocus) { try source.selectAllText() }
        // Input validation now confirms the client immediately after the
        // containment getter, before returning the editor to selection code.
        #expect(message.contains("Keyboard focus changed during input validation"), "\(message)")
        #expect(first.currentEditor() == nil && next.currentEditor() === editor)
        #expect(window.firstResponder === editor)
        #expect(first.stringValue == "draft" && next.stringValue == "target" && editor.string == "target")
        #expect(editor.selectedRange() == local)
        #expect(try host.byRole(.textField, name: "target").exactlyOne().isFocused)
        try host.checkIsolation()
    }
}

@MainActor
private final class EditorOwner: NSObject, NSWindowDelegate {
    var editor = LocalEditor()
    func windowWillReturnFieldEditor(_ sender: NSWindow, to client: Any?) -> Any? {
        editor.isFieldEditor = true
        return editor
    }
}

private final class LocalEditor: NSTextView {
    var afterIndex: (() -> Void)?
    var watch = false
    var changes = 0
    override func characterIndexForInsertion(at point: NSPoint) -> Int {
        let index = super.characterIndexForInsertion(at: point)
        let callback = afterIndex
        afterIndex = nil
        callback?()
        return index
    }
    override func setSelectedRange(
        _ range: NSRange, affinity: NSSelectionAffinity, stillSelecting: Bool
    ) {
        if watch { changes += 1 }
        super.setSelectedRange(range, affinity: affinity, stillSelecting: stillSelecting)
    }
}

private final class CheckingField: NSTextField {
    var transfer: (() -> Void)?
    private var targetReads = 0
    private var checkedEditor = false

    // After the route captures and confirms the target, wait for the
    // client's editor check, then transfer during the containment check.
    override var target: AnyObject? {
        get {
            if transfer != nil { targetReads += 1 }
            return super.target
        }
        set { super.target = newValue }
    }
    override func currentEditor() -> NSText? {
        let editor = super.currentEditor()
        if targetReads == 2 { checkedEditor = true }
        return editor
    }
    override func isDescendant(of view: NSView) -> Bool {
        if checkedEditor, view === superview, let action = transfer {
            transfer = nil
            action()
        }
        return super.isDescendant(of: view)
    }
}
