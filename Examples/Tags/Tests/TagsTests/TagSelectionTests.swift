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
    #expect(try field.get().value == "")
}
