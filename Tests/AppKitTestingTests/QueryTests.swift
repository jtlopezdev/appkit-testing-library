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

        let match = try host.getByRole(.button, name: "Submit request")
        #expect(match.name == "Submit request")
        #expect(try host.queryByRole(.button, name: "Go") == nil)
        #expect(try host.queryByRole(.textField, name: "Submit request") == nil)
        #expect(submit.window?.isVisible == false)
        #expect(submit.window?.isKeyWindow == false)
    }
}
