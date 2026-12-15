// SPDX-FileCopyrightText: 2026 AppKitTesting contributors
// SPDX-License-Identifier: MPL-2.0

import AppKit
import AppKitTesting
import Testing

@MainActor
struct FieldInspectionTests {
    @Test(arguments: [false, true])
    func checkingTheFieldCanHandItsEditorToAnotherControl(stable: Bool) throws {
        let first = FormatField(string: "first")
        let other = NSTextField(string: "other")
        let root = NSView()
        for (field, y) in [(first as NSTextField, 60), (other, 20)] {
            field.frame = NSRect(x: 20, y: y, width: 210, height: 24)
            field.setAccessibilityLabel(field.stringValue)
            root.addSubview(field)
        }
        let host = try AppKitHost(root)
        let window = try #require(root.window)
        let owner = EditorOwner()
        window.delegate = owner
        defer {
            first.inspect = nil
            window.delegate = nil
            host.close()
        }
        let input = try host.getByRole(.textField, name: "first")
        try input.focus()
        let editor = owner.editor
        try #require(first.currentEditor() === editor && editor === window.firstResponder)
        // The first read checks the field alone. On the next read the
        // host is checking that field with the newly acquired editor.
        var checks = 0
        first.inspect = {
            checks += 1
            if checks == 2 {
                first.inspect = nil
                _ = window.makeFirstResponder(other)
                root.layoutSubtreeIfNeeded()
                // Count only composition reads after the handoff and layout.
                editor.watching = true
            }
        }
        expectFailure(.noFocus) {
            if stable {
                try input.placeCaretAtCenterIfStable()
            } else {
                try input.placeCaretAtCenter()
            }
        }
        editor.watching = false
        #expect(checks == 2)
        #expect(editor.reads == 0)
        #expect(first.currentEditor() == nil)
        #expect(other.currentEditor() === editor && editor === window.firstResponder)
        #expect(first.stringValue == "first" && editor.string == "other")
        #expect(editor.selectedRange() == NSRange(location: 0, length: 5))
        #expect(try host.getByRole(.textField, name: "other").hasFocus())
        try host.checkIsolation()
    }
}

private final class FormatField: NSTextField {
    var inspect: (() -> Void)?
    override var allowsEditingTextAttributes: Bool {
        get {
            inspect?()
            return super.allowsEditingTextAttributes
        }
        set { super.allowsEditingTextAttributes = newValue }
    }
}

@MainActor
private final class EditorOwner: NSObject, NSWindowDelegate {
    let editor = SharedEditor()
    func windowWillReturnFieldEditor(_ sender: NSWindow, to client: Any?) -> Any? {
        editor.isFieldEditor = true
        return editor
    }
}

private final class SharedEditor: NSTextView {
    var watching = false
    var reads = 0
    override func hasMarkedText() -> Bool {
        if watching { reads += 1 }
        return super.hasMarkedText()
    }
}
