import AppKit
import AppKitTesting
import Testing

@Test(arguments: [false, true]) @MainActor
func undoingATagCorrectionPreservesTheOriginalTag(textKit2: Bool) async throws {
    let editor = NSTextView(usingTextLayoutManager: textKit2)
    editor.frame = NSRect(x: 20, y: 80, width: 260, height: 100)
    editor.isRichText = false
    editor.allowsUndo = true
    editor.isAutomaticSpellingCorrectionEnabled = false
    editor.setAccessibilityLabel("Tags")
    let history = TagHistory()
    editor.delegate = history
    let undo = NSButton(title: "Undo", target: history, action: #selector(TagHistory.undo))
    let redo = NSButton(title: "Redo", target: history, action: #selector(TagHistory.redo))
    let panel = NSView()
    panel.addSubview(editor)
    for (i, button) in [undo, redo].enumerated() {
        button.frame = NSRect(x: 20 + 110 * i, y: 20, width: 100, height: 32)
        panel.addSubview(button)
    }
    let host = try AppKitHost(panel)
    defer { host.close() }
    let tags = host.byRole(.textArea, name: "Tags")
    try tags.get().focus()
    try #require(editor.undoManager === history.manager && history.manager.groupsByEvent)
    try host.typeText("cat")
    #expect(try tags.get().value == "cat")

    // Let AppKit finish the first undo group before replacing a character.
    try await host.waitUntil("the initial typing group closes") {
        history.manager.groupingLevel == 0
    }
    try host.pressKey(.leftArrow, modifiers: .shift)
    #expect(try tags.get().textSelection().text == "t")
    try host.typeText("r")
    #expect(try tags.get().value == "car")
    try #require(history.manager.canUndo)
    try host.getByRole(.button, name: "Undo").press(requiringCenterHit: true)
    let restored = try tags.get()
    #expect(restored.value == "cat")
    // In this unordered window TextKit 2 leaves a caret. In the
    // foreground key window both engines selected the restored letter.
    let selection = try restored.textSelection()
    let range = textKit2 ? NSRange(location: 3, length: 0) : NSRange(location: 2, length: 1)
    #expect(selection.range == range)
    #expect(selection.text == (textKit2 ? "" : "t"))
    #expect(editor.selectedRange() == range)
    #expect(try restored.hasFocus())
    #expect(history.manager.canUndo && history.manager.canRedo)
    try host.getByRole(.button, name: "Redo").press(requiringCenterHit: true)
    #expect(try tags.get().value == "car")
    #expect(try tags.get().textSelection().range == NSRange(location: 3, length: 0))
    #expect(!history.manager.canRedo)
    #expect((editor.textLayoutManager != nil) == textKit2)
    #expect(try tags.get().hasFocus())
    try host.checkIsolation()
}

@MainActor
private final class TagHistory: NSObject, NSTextViewDelegate {
    let manager = UndoManager()

    func undoManager(for view: NSTextView) -> UndoManager? { manager }
    @objc func undo(_ sender: NSButton) { manager.undo() }
    @objc func redo(_ sender: NSButton) { manager.redo() }
}
