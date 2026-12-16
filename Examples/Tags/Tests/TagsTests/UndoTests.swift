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
    try tags.exactlyOne().focusForEditing()
    try #require(editor.undoManager === history.manager && history.manager.groupsByEvent)
    try host.typePrintableASCII("cat")
    let original = try tags.read()
    #expect(original.value == "cat")

    // Let AppKit finish the first undo group before replacing a character.
    try await host.waitUntil("the initial typing group closes") {
        history.manager.groupingLevel == 0
    }
    try host.pressKey(.leftArrow, modifiers: .shift)
    #expect(try tags.exactlyOne().textSelection().text == "t")
    try host.typePrintableASCII("r")
    let corrected = try tags.read()
    #expect(corrected.value == "car")
    try #require(history.manager.canUndo)
    try host.byRole(.button, name: "Undo").exactlyOne().press(requiringCenterHit: true)
    let restored = try tags.exactlyOne()
    #expect(restored.atLookup.value == "cat")
    // In this unordered window TextKit 2 leaves a caret. In the
    // foreground key window both engines selected the restored letter.
    let selection = try restored.textSelection()
    let range = textKit2 ? NSRange(location: 3, length: 0) : NSRange(location: 2, length: 1)
    #expect(selection.range == range)
    #expect(selection.text == (textKit2 ? "" : "t"))
    #expect(editor.selectedRange() == range)
    #expect(try restored.hasFocusNow())
    #expect(history.manager.canUndo && history.manager.canRedo)
    try host.byRole(.button, name: "Redo").exactlyOne().press(requiringCenterHit: true)
    let redone = try tags.read()
    #expect(redone.value == "car")
    #expect(try tags.exactlyOne().textSelection().range == NSRange(location: 3, length: 0))
    #expect(!history.manager.canRedo)
    #expect((editor.textLayoutManager != nil) == textKit2)
    #expect(try tags.exactlyOne().hasFocusNow())
    try host.checkIsolation()
}

@MainActor
private final class TagHistory: NSObject, NSTextViewDelegate {
    let manager = UndoManager()

    func undoManager(for view: NSTextView) -> UndoManager? { manager }
    @objc func undo(_ sender: NSButton) { manager.undo() }
    @objc func redo(_ sender: NSButton) { manager.redo() }
}
