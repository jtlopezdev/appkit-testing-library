import AppKit
import AppKitTesting
import Tags
import Testing

@Test @MainActor
func revisingATagUsesTheSelectedText() throws {
    let host = try AppKitHost(TagEditor())
    defer { host.close() }
    let field = host.byRole(.textField, name: "Tag")
    try field.exactlyOne().focusForEditing()
    try host.typePrintableASCII("swift draft")
    let draft = try field.read()
    #expect(draft.value == "swift draft")
    try host.pressKey(.leftArrow, modifiers: .command)
    #expect(try field.exactlyOne().textSelection().range.location == 0)
    try host.pressKey(.rightArrow, modifiers: [.command, .shift])
    #expect(try field.exactlyOne().textSelection().text == "swift draft")
    try host.typePrintableASCII("appkit")
    let replacement = try field.read()
    #expect(replacement.value == "appkit")

    try host.byRole(.button, name: "Add tag").exactlyOne().press(requiringCenterHit: true)
    let confirmation = try host.byRole(.staticText, name: "Added appkit").read()
    #expect(confirmation.value == "Added appkit")
    let remainingText = try field.read().value
    #expect(remainingText == "")
}

@Test @MainActor
func replacingAnEmojiPreservesTheAccentedTag() throws {
    let host = try AppKitHost(TagEditor())
    defer { host.close() }
    let tag = host.byRole(.textField, name: "Tag")
    let input = try tag.exactlyOne()
    try input.focusForEditing()
    #expect(try input.hasFocusNow())
    let prefix = "cafe\u{301}"
    try host.insertText(prefix + "🌱")
    let initialTag = try tag.read()
    #expect(initialTag.value == "café🌱")
    try host.pressKey(.leftArrow, modifiers: .shift)
    let selection = try tag.exactlyOne().textSelection()
    #expect(selection.text == "🌱")
    #expect(selection.range.location == prefix.utf16.count && selection.range.length == 2)

    try host.insertText("☕")
    let edited = try tag.exactlyOne()
    #expect(edited.atLookup.value?.utf16.elementsEqual((prefix + "☕").utf16) == true)
    #expect(try edited.textSelection().range.length == 0)
    try host.byRole(.button, name: "Add tag").exactlyOne().press(requiringCenterHit: true)
    let confirmation = try host.byRole(.staticText, name: "Added café☕").read()
    #expect(confirmation.value == "Added café☕")
    let remainingText = try tag.read().value
    #expect(remainingText == "")
}

@Test @MainActor
func insertingAndReplacingATagUseDifferentSelections() throws {
    let editor = TagEditor()
    let host = try AppKitHost(editor)
    defer { host.close() }
    let tag = host.byRole(.textField, name: "Tag")
    try tag.exactlyOne().focusForEditing()
    try host.typePrintableASCII("mac")
    let original = try tag.read()
    #expect(original.value == "mac")

    // This field uses natural alignment. Its center is in the empty space
    // after the word in a left-to-right layout and before it in a mirrored one.
    let mirrored = editor.view.userInterfaceLayoutDirection == .rightToLeft
    let offset = mirrored ? 0 : 3
    let expected = mirrored ? "OSmac" : "macOS"
    try tag.exactlyOne().placeCaretAtCenter(requiringStableIndex: true)
    let caret = try tag.exactlyOne().textSelection()
    #expect(caret.range == NSRange(location: offset, length: 0))
    try host.typePrintableASCII("OS")
    let inserted = try tag.exactlyOne()
    #expect(inserted.atLookup.value == expected)
    let afterInsertion = try inserted.textSelection()
    #expect(afterInsertion.range == NSRange(location: offset + 2, length: 0))

    try tag.exactlyOne().selectAllText()
    let selected = try tag.exactlyOne().textSelection()
    #expect(selected.range == NSRange(location: 0, length: 5))
    #expect(selected.text == expected)
    try host.typePrintableASCII("AppKit")
    let replacement = try tag.read()
    #expect(replacement.value == "AppKit")
    try host.byRole(.button, name: "Add tag").exactlyOne().press(requiringCenterHit: true)
    let confirmation = try host.byRole(.staticText, name: "Added AppKit").read()
    #expect(confirmation.value == "Added AppKit")
    let remainingText = try tag.read().value
    #expect(remainingText == "")
}
