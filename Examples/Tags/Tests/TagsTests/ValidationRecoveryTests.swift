import AppKitTesting
import Tags
import Testing

@Test(arguments: [false, true])
@MainActor
func correctingAnEmptySubmissionUsesTheFocusLeftByValidation(useReturn: Bool) throws {
    let recorder = AnnouncementRecorder()
    let editor = TagEditor()
    editor.announce = recorder.record
    let host = try AppKitHost(editor)
    defer { host.close() }
    let field = host.byRole(.textField, name: "Tag")
    let add = host.byRole(.button, name: "Add tag")
    let initialText = try field.read().value
    #expect(initialText == "")
    let initialMessage = try host.byRole(.staticText, name: "No tags yet").read()
    #expect(initialMessage.value == "No tags yet")
    #expect(recorder.requestCount == 0)

    try add.exactlyOne().press(requiringCenterHit: true)
    let errorMessage = try host.byRole(.staticText, name: "Enter a tag").read()
    #expect(errorMessage.value == "Enter a tag")
    #expect(try recorder.messages(in: host) == ["Enter a tag"])
    #expect(recorder.requestCount == 1)
    let rejectedText = try field.read().value
    #expect(rejectedText == "")
    // Refocusing here could hide a validation error.
    let focused = try field.exactlyOne().isFocused
    try #require(focused)
    try host.typePrintableASCII(" goldx")
    let draft = try field.read()
    #expect(draft.value == " goldx")
    try host.pressKey(.leftArrow, modifiers: .shift)
    try #require(try field.exactlyOne().textSelection.text == "x")
    try host.typePrintableASCII(" ")
    let corrected = try field.read()
    #expect(corrected.value == " gold ")
    let pendingMessage = try host.byRole(.staticText, name: "Enter a tag").read()
    #expect(pendingMessage.value == "Enter a tag")

    if useReturn {
        let handled = try add.exactlyOne().performKeyEquivalent(.return)
        #expect(handled)
    } else {
        try add.exactlyOne().press(requiringCenterHit: true)
    }
    let confirmation = try host.byRole(.staticText, name: "Added gold").read()
    #expect(confirmation.value == "Added gold")
    let remainingText = try field.read().value
    #expect(remainingText == "")
    #expect(try recorder.messages(in: host) == ["Enter a tag", "Added gold"])
    let window = try #require(editor.view.window)
    let snapshot = recorder.snapshot(for: window)
    #expect(snapshot.totalCount == 2)
    #expect(snapshot.requests.map(\.message) == ["Enter a tag", "Added gold"])
    #expect(snapshot.otherCount == 0)
    try host.checkIsolation()
}
