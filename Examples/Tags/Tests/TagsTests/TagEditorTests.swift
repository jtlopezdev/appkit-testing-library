import AppKitTesting
import Tags
import Testing

@Test @MainActor
func addingATagUpdatesTheConfirmation() throws {
    let host = try AppKitHost(TagEditor())
    defer { host.close() }

    try host.getByRole(.textField, name: "Tag").focus()
    try host.typeText("swift")
    try host.getByRole(.button, name: "Add tag").press(requiringCenterHit: true)

    let confirmation = try host.getByRole(.staticText, name: "Added swift")
    #expect(confirmation.value == "Added swift")
    let remainingText = try host.getByRole(.textField, name: "Tag").value
    #expect(remainingText == "")
}
