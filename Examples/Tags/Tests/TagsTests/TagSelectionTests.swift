import AppKit
import AppKitTesting
import Tags
import Testing

@Test @MainActor
func revisingATagUsesTheSelectedText() throws {
    let host = try AppKitHost(TagEditor())
    defer { host.close() }
    let field = host.byRole(.textField, name: "Tag")
    try field.get().focus()
    try host.typeText("swift draft")
    #expect(try field.get().value == "swift draft")
    try host.pressKey(.leftArrow, modifiers: .command)
    #expect(try field.get().textSelection().range.location == 0)
    try host.pressKey(.rightArrow, modifiers: [.command, .shift])
    #expect(try field.get().textSelection().text == "swift draft")
    try host.typeText("appkit")
    #expect(try field.get().value == "appkit")

    try host.getByRole(.button, name: "Add tag").press(requiringCenterHit: true)
    #expect(try host.getByRole(.staticText, name: "Added appkit").value == "Added appkit")
    let remainingText = try field.get().value
    #expect(remainingText == "")
}

@Test @MainActor
func replacingAnEmojiPreservesTheAccentedTag() throws {
    let host = try AppKitHost(TagEditor())
    defer { host.close() }
    let tag = host.byRole(.textField, name: "Tag")
    try tag.get().focus()
    #expect(try tag.get().hasFocus())
    let prefix = "cafe\u{301}"
    try host.insertText(prefix + "🌱")
    #expect(try tag.get().value == "café🌱")
    try host.pressKey(.leftArrow, modifiers: .shift)
    let selection = try tag.get().textSelection()
    #expect(selection.text == "🌱")
    #expect(selection.range.location == prefix.utf16.count && selection.range.length == 2)

    try host.insertText("☕")
    let edited = try tag.get()
    #expect(edited.value?.utf16.elementsEqual((prefix + "☕").utf16) == true)
    #expect(try edited.textSelection().range.length == 0)
    try host.getByRole(.button, name: "Add tag").press(requiringCenterHit: true)
    #expect(try host.getByRole(.staticText, name: "Added café☕").value == "Added café☕")
    let remainingText = try tag.get().value
    #expect(remainingText == "")
}

@Test @MainActor
func insertingAndReplacingATagUseDifferentSelections() throws {
    let editor = TagEditor()
    let host = try AppKitHost(editor)
    defer { host.close() }
    let tag = host.byRole(.textField, name: "Tag")
    try tag.get().focus()
    try host.typeText("mac")
    #expect(try tag.get().value == "mac")

    // This field uses natural alignment. Its center is in the empty space
    // after the word in a left-to-right layout and before it in a mirrored one.
    let mirrored = editor.view.userInterfaceLayoutDirection == .rightToLeft
    let offset = mirrored ? 0 : 3
    let expected = mirrored ? "OSmac" : "macOS"
    try tag.get().placeCaretAtCenterIfStable()
    let caret = try tag.get().textSelection()
    #expect(caret.range == NSRange(location: offset, length: 0))
    try host.typeText("OS")
    let inserted = try tag.get()
    #expect(inserted.value == expected)
    let afterInsertion = try inserted.textSelection()
    #expect(afterInsertion.range == NSRange(location: offset + 2, length: 0))

    try tag.get().selectAllText()
    let selected = try tag.get().textSelection()
    #expect(selected.range == NSRange(location: 0, length: 5))
    #expect(selected.text == expected)
    try host.typeText("AppKit")
    #expect(try tag.get().value == "AppKit")
    try host.getByRole(.button, name: "Add tag").press(requiringCenterHit: true)
    #expect(try host.getByRole(.staticText, name: "Added AppKit").value == "Added AppKit")
    let remainingText = try tag.get().value
    #expect(remainingText == "")
}
