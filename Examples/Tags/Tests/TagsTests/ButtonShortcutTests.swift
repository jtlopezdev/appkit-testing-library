import AppKitTesting
import Tags
import Testing

@Test @MainActor
func returnAddsTheCurrentTagThroughTheDefaultButton() throws {
    let host = try AppKitHost(TagEditor())
    defer { host.close() }
    let field = host.byRole(.textField, name: "Tag")
    try field.get().focus()
    try host.typeText("appkit")
    #expect(try field.get().value == "appkit")
    #expect(try host.getByRole(.staticText, name: "No tags yet").value == "No tags yet")

    let add = try host.getByRole(.button, name: "Add tag")
    let handled = try add.performKeyEquivalent(.return)
    #expect(handled)
    let remainingText = try field.get().value
    #expect(remainingText == "")
    #expect(try host.getByRole(.staticText, name: "Added appkit").value == "Added appkit")
}
