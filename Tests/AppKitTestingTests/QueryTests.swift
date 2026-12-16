import AppKit
import AppKitTesting
import Testing

@Suite(.serialized)
@MainActor
struct QueryTests {
    @Test func realButtonUsesItsAccessibleName() throws {
        let submit = NSButton(title: "Go", target: nil, action: nil)
        submit.setAccessibilityLabel("Submit request")
        let host = try AppKitHost(submit)
        defer { host.close() }

        let match = try host.byRole(.button, name: "Submit request").exactlyOne()
        #expect(match.atLookup.name == "Submit request")
        #expect(try host.byRole(.button, name: "Go").atMostOne() == nil)
        #expect(try host.byRole(.textField, name: "Submit request").atMostOne() == nil)
        #expect(submit.window?.isVisible == false)
        #expect(submit.window?.isKeyWindow == false)
    }
}
