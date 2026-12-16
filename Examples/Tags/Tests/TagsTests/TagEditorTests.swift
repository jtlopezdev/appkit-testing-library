import AppKitTesting
import Tags
import Testing

@Test @MainActor
func addingATagUpdatesTheConfirmation() throws {
    let host = try AppKitHost(TagEditor())
    defer { host.close() }

    let tag = host.byRole(.textField, name: "Tag")
    try tag.exactlyOne().focusForEditing()
    try host.typePrintableASCII("swift")
    try host.byRole(.button, name: "Add tag").exactlyOne().press(requiringCenterHit: true)

    let confirmation = try host.byRole(.staticText, name: "Added swift").read()
    #expect(confirmation.value == "Added swift")
    let remainingText = try tag.read().value
    #expect(remainingText == "")
}
