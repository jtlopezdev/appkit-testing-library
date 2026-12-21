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

@Test @MainActor
func discardRequestChangesTheDraftOnlyAfterConfirmation() throws {
    let window = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 300, height: 120),
        styleMask: .titled, backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    defer { window.close() }
    let prepared = try PreparedWindow(window)
    defer { prepared.host.close() }
    var tags = ["draft"]
    let alert = NSAlert()
    alert.messageText = "Discard tags?"
    alert.addButton(withTitle: "Cancel")
    alert.addButton(withTitle: "Discard").hasDestructiveAction = true
    let request = try prepared.captureAlert(alert, for: window, escapeResponse: .alertFirstButtonReturn) {
        if $0 == .alertSecondButtonReturn { tags.removeAll() }
    }
    #expect(tags == ["draft"])
    try #require(request.buttons.map(\.title) == ["Cancel", "Discard"])
    try request.respond(at: 1)
    #expect(tags.isEmpty)
}
