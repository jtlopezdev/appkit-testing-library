import AppKit
import AppKitTesting
import Testing

@Test @MainActor
func discardingTagsRequiresAnExplicitChoice() throws {
    let alert = NSAlert()
    alert.messageText = "Discard tags?"
    alert.addButton(withTitle: "Cancel").keyEquivalent = "\u{1b}"
    alert.addButton(withTitle: "Discard").hasDestructiveAction = true
    alert.layout()
    let panel = try PreparedWindow(alert.window)
    defer { panel.host.close() }
    _ = try panel.host.button("Cancel")
    let choices = try panel.buttons(in: alert)
    try #require(choices.map(\.title) == ["Cancel", "Discard"])
    #expect(choices[0].key == "\u{1b}")
    #expect(choices[1].destructive && !choices[1].isDefault)
}
