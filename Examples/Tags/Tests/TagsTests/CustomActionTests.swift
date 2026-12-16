import AppKit
import AppKitTesting
import Testing

@Test @MainActor
func aDisabledNoteStillAdvertisesItsCustomActions() throws {
    let note = NSButton(title: "Note", target: nil, action: nil)
    note.isEnabled = false
    let exposed = try #require(
        NSAccessibility.unignoredDescendant(of: note) as? any NSAccessibilityProtocol)
    var calls = 0
    let actions = ["Archive", "Pin"].map { name in
        NSAccessibilityCustomAction(name: name) {
            calls += 1
            return true
        }
    }
    exposed.setAccessibilityCustomActions(actions)

    let host = try AppKitHost(note)
    defer { host.close() }
    let button = try host.byRole(.button, name: "Note").exactlyOne()
    #expect(!button.atLookup.isEnabled)
    #expect(try button.customActionNames() == ["Archive", "Pin"])
    #expect(calls == 0)
}
