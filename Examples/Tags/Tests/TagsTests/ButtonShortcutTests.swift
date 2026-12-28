import AppKitTesting
import Tags
import Testing

@Test @MainActor
func theTagEditorWindowLeavesCommandLeftForEditing() throws {
    let host = try AppKitHost(TagEditor())
    defer { host.close() }
    let field = host.byRole(.textField, name: "Tag")
    let tag = try field.exactlyOne()
    try tag.focus()
    try host.typePrintableASCII("jade")
    let before = try tag.textSelection
    #expect(try !host.performWindowKeyEquivalent(commandArrow: .leftArrow))
    #expect(try tag.isFocused)
    #expect(try tag.textSelection.range == before.range)
    #expect(try field.read().value == "jade")
    try host.checkIsolation()
}

@Test @MainActor
func returnAddsTheCurrentTagThroughTheDefaultButton() throws {
    let host = try AppKitHost(TagEditor())
    defer { host.close() }
    let field = host.byRole(.textField, name: "Tag")
    try field.exactlyOne().focus()
    try host.typePrintableASCII("appkit")
    let typed = try field.read()
    #expect(typed.value == "appkit")
    let initialMessage = try host.byRole(.staticText, name: "No tags yet").read()
    #expect(initialMessage.value == "No tags yet")

    let add = try host.byRole(.button, name: "Add tag").exactlyOne()
    let handled = try add.performKeyEquivalent(.return)
    #expect(handled)
    let remainingText = try field.read().value
    #expect(remainingText == "")
    let confirmation = try host.byRole(.staticText, name: "Added appkit").read()
    #expect(confirmation.value == "Added appkit")
}
