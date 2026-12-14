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
    try tag.get().focus(requiringCenterHit: true)
    try host.typeText("jade")
    #expect(try tag.get().value == "jade")
    #expect(try bound.get().value == (continuous ? "jade" : ""))
    #expect(try receipt.get().value == "No review")
    try #require(try tag.get().hasFocus())
    let tab = input == .tabThenButton || input == .tabThenShortcut
    if tab {
        try host.pressKey(.tab)
        try #require(try notes.get().hasFocus())
        try #require(try bound.get().value == "jade")
        #expect(try receipt.get().value == "No review")
    }
    try #require(try review.get().isEnabled)
    switch input {
    case .button, .tabThenButton: try review.get().press(requiringCenterHit: true)
    case .shortcut, .tabThenShortcut:
        let accepted = try review.get().performKeyEquivalent(.return)
        #expect(accepted)
    case .editor: try host.pressKey(.return)
    }
    let value = continuous || tab || input == .editor ? "jade" : ""
    #expect(try tag.get().value == "jade")
    #expect(try bound.get().value == value)
    #expect(try receipt.get().value == (input == .editor ? "No review" : "Review 1 [\(value)]"))
    #expect(try notes.get().hasFocus() == tab)
    #expect(try tag.get().hasFocus() == !tab)
    try host.checkIsolation()
}
