import AppKitTesting
import Tags
import Testing

@Test(arguments: [false, true])
@MainActor
func correctingAnEmptySubmissionUsesTheFocusLeftByValidation(useReturn: Bool) throws {
    let host = try AppKitHost(TagEditor())
    defer { host.close() }
    let field = host.byRole(.textField, name: "Tag")
    let add = host.byRole(.button, name: "Add tag")
    let initialText = try field.get().value
    #expect(initialText == "")
    #expect(try host.getByRole(.staticText, name: "No tags yet").value == "No tags yet")

    try add.get().press(requiringCenterHit: true)
    #expect(try host.getByRole(.staticText, name: "Enter a tag").value == "Enter a tag")
    let rejectedText = try field.get().value
    #expect(rejectedText == "")
    // Refocusing here could hide a validation error.
    let focused = try field.get().hasFocus()
    try #require(focused == true)
    try host.typeText(" goldx")
    #expect(try field.get().value == " goldx")
    try host.pressKey(.leftArrow, modifiers: .shift)
    try #require(try field.get().textSelection().text == "x")
    try host.typeText(" ")
    #expect(try field.get().value == " gold ")
    #expect(try host.getByRole(.staticText, name: "Enter a tag").value == "Enter a tag")

    if useReturn {
        let handled = try add.get().performKeyEquivalent(.return)
        #expect(handled)
    } else {
        try add.get().press(requiringCenterHit: true)
    }
    #expect(try host.getByRole(.staticText, name: "Added gold").value == "Added gold")
    let remainingText = try field.get().value
    #expect(remainingText == "")
    try host.checkIsolation()
}
