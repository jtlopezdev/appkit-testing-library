import AppKitTesting
import Testing

enum ReviewInput: CaseIterable {
    case button, shortcut, editor, tabThenButton, tabThenShortcut
}

@Test(arguments: [false, true], ReviewInput.allCases)
@MainActor
func theButtonReadsTheBoundValueAtTheTimeOfTheAction(continuous: Bool, input: ReviewInput) throws {
    let host = try AppKitHost(BoundTagForm(continuous: continuous))
    defer { host.close() }
    let tag = host.byRole(.textField, name: "Tag")
    let notes = host.byRole(.textField, name: "Notes")
    let review = host.byRole(.button, name: "Review")
    let bound = host.byRole(.staticText, identifier: "boundName")
    let receipt = host.byRole(.staticText, identifier: "review")
    try tag.exactlyOne().focusForEditing(requiringCenterHit: true)
    try host.typePrintableASCII("jade")
    let typed = try tag.read()
    #expect(typed.value == "jade")
    let initialBoundValue = try bound.read()
    #expect(initialBoundValue.value == (continuous ? "jade" : ""))
    let initialReceipt = try receipt.read()
    #expect(initialReceipt.value == "No review")
    try #require(try tag.exactlyOne().hasFocusNow())
    let tab = input == .tabThenButton || input == .tabThenShortcut
    if tab {
        try host.pressKey(.tab)
        try #require(try notes.exactlyOne().hasFocusNow())
        let committedValue = try bound.read()
        try #require(committedValue.value == "jade")
        let receiptAfterTab = try receipt.read()
        #expect(receiptAfterTab.value == "No review")
    }
    let submit = try review.exactlyOne()
    try #require(submit.atLookup.isEnabled)
    switch input {
    case .button, .tabThenButton: try submit.press(requiringCenterHit: true)
    case .shortcut, .tabThenShortcut:
        let accepted = try submit.performKeyEquivalent(.return)
        #expect(accepted)
    case .editor: try host.pressKey(.return)
    }
    let expectedValue = continuous || tab || input == .editor ? "jade" : ""
    let finalText = try tag.read()
    #expect(finalText.value == "jade")
    let finalBoundValue = try bound.read()
    #expect(finalBoundValue.value == expectedValue)
    let finalReceipt = try receipt.read()
    #expect(finalReceipt.value == (input == .editor ? "No review" : "Review 1 [\(expectedValue)]"))
    #expect(try notes.exactlyOne().hasFocusNow() == tab)
    #expect(try tag.exactlyOne().hasFocusNow() == !tab)
    try host.checkIsolation()
}
