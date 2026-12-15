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
func appendingAndReplacingATagUseDifferentSelections() throws {
    let host = try AppKitHost(TagEditor())
    defer { host.close() }
    let tag = host.byRole(.textField, name: "Tag")
    try tag.get().focus()
    try host.typeText("mac")
    #expect(try tag.get().value == "mac")

    try tag.get().placeCaretAtCenterIfStable()
    let caret = try tag.get().textSelection()
    #expect(caret.range.location == 3 && caret.range.length == 0)
    try host.typeText("OS")
    #expect(try tag.get().value == "macOS")

    try tag.get().selectAllText()
    #expect(try tag.get().textSelection().text == "macOS")
    try host.typeText("AppKit")
    #expect(try tag.get().value == "AppKit")
    try host.getByRole(.button, name: "Add tag").press(requiringCenterHit: true)
    #expect(try host.getByRole(.staticText, name: "Added AppKit").value == "Added AppKit")
    let remainingText = try tag.get().value
    #expect(remainingText == "")
}
