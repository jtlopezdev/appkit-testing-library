import AppKit
import AppKitTesting
import Testing

@MainActor
struct CommitBoundaryTests {
    @Test func aSharedEditorCannotCommitToANewClientDuringValidation() throws {
        let first = NSTextField(string: "One")
        let second = NSTextField(string: "Two")
        let host = try AppKitHost(NSStackView(views: [first, second]))
        defer { host.close() }
        let owner = EditorOwner()
        let window = try #require(first.window)
        window.delegate = owner
        defer { window.delegate = nil }
        try #require(window.makeFirstResponder(first))
        let editor = owner.editor
        try #require(window.firstResponder === editor && first.currentEditor() === editor)
        editor.onRead = { _ = window.makeFirstResponder(second) }
        expectFailure(.noFocus) { try host.insertText("春") }
        #expect(editor.onRead == nil)
        #expect(window.firstResponder === editor && second.currentEditor() === editor)
        #expect(first.stringValue == "One")
        #expect(editor.string == "Two")
        #expect(editor.commits.isEmpty)
        try host.checkIsolation()
    }

    enum Change: CaseIterable { case keep, moveFocus, hide, readOnly }

    @Test(arguments: Change.allCases)
    func theOriginalTextViewMustStillAcceptTheCommit(_ change: Change) throws {
        let editor = CommitEditor(frame: NSRect(x: 20, y: 80, width: 260, height: 60))
        let other = NSTextField(string: "Other")
        other.frame = NSRect(x: 20, y: 20, width: 200, height: 24)
        let root = NSView()
        root.addSubview(editor)
        root.addSubview(other)
        let host = try AppKitHost(root)
        defer { host.close() }
        let window = try #require(root.window)
        try host.byRole(.textArea).exactlyOne().focusForEditing()
        try #require(window.firstResponder === editor)
        editor.onRead = {
            switch change {
            case .keep: break
            case .moveFocus: _ = window.makeFirstResponder(other)
            case .hide: editor.isHidden = true
            case .readOnly: editor.isEditable = false
            }
        }
        if change == .keep {
            try host.insertText("春🌙")
            #expect(editor.commits == ["春🌙"])
            #expect(editor.string == "春🌙")
            #expect(editor.selectedRange() == NSRange(location: 3, length: 0))
        } else {
            expectFailure(change == .readOnly ? .disabled : .noFocus) { try host.insertText("春🌙") }
            #expect(editor.commits.isEmpty)
            #expect(editor.string.isEmpty)
        }
        #expect(editor.onRead == nil)
        #expect(editor.isEditable == (change != .readOnly))
        #expect(editor.isHidden == (change == .hide))
        #expect(other.stringValue == "Other")
        // Hiding a first responder can move focus to the next field too.
        if change == .moveFocus {
            #expect(other.currentEditor() === window.firstResponder)
        }
        if change == .hide || change == .moveFocus {
            #expect(window.firstResponder !== editor)
        }
        if let next = other.currentEditor() { #expect(next.string == "Other") }
        try host.checkIsolation()
    }

    @Test func anEditabilityCheckCannotAttachAForeignResponder() throws {
        let editor = CommitEditor()
        let other = NSView()
        let host = try AppKitHost(editor)
        let second = try AppKitHost(other)
        defer {
            host.close()
            second.close()
        }
        try host.byRole(.textArea).exactlyOne().focusForEditing()
        let next = editor.nextResponder
        defer { editor.nextResponder = next }
        editor.onRead = { editor.nextResponder = other }
        expectFailure(.isolation) { try host.insertText("冬") }
        #expect(editor.nextResponder === other)
        #expect(editor.window?.firstResponder === editor)
        #expect(editor.commits.isEmpty)
        #expect(editor.string.isEmpty)
        try host.checkIsolation()
        try second.checkIsolation()
    }
}

@MainActor
private final class EditorOwner: NSObject, NSWindowDelegate {
    let editor = CommitEditor()
    func windowWillReturnFieldEditor(_ sender: NSWindow, to client: Any?) -> Any? {
        editor.isFieldEditor = true
        return editor
    }
}

private final class CommitEditor: NSTextView {
    var onRead: (() -> Void)?
    var commits: [String] = []

    override var isEditable: Bool {
        get {
            let editable = super.isEditable
            let callback = onRead
            onRead = nil
            callback?()
            return editable
        }
        set { super.isEditable = newValue }
    }

    override func insertText(_ string: Any, replacementRange: NSRange) {
        commits.append(String(describing: string))
        if isEditable { super.insertText(string, replacementRange: replacementRange) }
    }
}
