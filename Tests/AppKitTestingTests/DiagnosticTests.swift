import AppKit
import AppKitTesting
import Testing

@MainActor
struct DiagnosticTests {
    @Test func ambiguityReportsRealMatchesOutsideTheTreePreviewAndSafeQueries() throws {
        let root = NSView()
        for index in 0..<50 { root.addSubview(NSTextField(labelWithString: "Item \(index)")) }
        let title = #"Send "now"\next"#
        let identifier = "first\nline"
        for name in ["Editor", "Footer"] {
            let group = NSView()
            group.setAccessibilityElement(true)
            group.setAccessibilityRole(.group)
            group.setAccessibilityLabel(name)
            let send = NSButton(title: title, target: nil, action: nil)
            if name == "Editor" { send.setAccessibilityIdentifier(identifier) }
            group.addSubview(send)
            root.addSubview(group)
        }
        let host = try AppKitHost(root)
        defer { host.close() }
        let error = try failure { try host.getByRole(.button, name: title) }
        #expect(error.reason == .ambiguous)
        #expect(error.candidates.count == 2)
        #expect(error.description.contains("Footer"))
        #expect(error.description.contains("Editor"))
        let editor = try #require(error.candidates.first { $0.identifier == identifier })
        #expect(editor.path.contains { $0.contains("Editor") })
        #expect(
            editor.suggestedQuery
                == "try host.getByRole(.button, name: \(title.debugDescription), identifier: \(identifier.debugDescription))"
        )
        let footer = try #require(error.candidates.first { $0.identifier == nil })
        #expect(
            footer.suggestedQuery
                == "try host.getByRole(.button, name: \(title.debugDescription), within: host.getByRole(.group, name: \"Footer\"))"
        )
        let bytes = try JSONEncoder().encode(error.candidates)
        #expect(try JSONDecoder().decode([QueryCandidate].self, from: bytes) == error.candidates)
    }

    @Test func indistinguishableButtonsGetNoMisleadingSuggestionsOrFieldData() throws {
        let root = NSView()
        let field = NSTextField(string: "PRIVATE")
        field.setAccessibilityLabel("Account")
        root.addSubview(field)
        for _ in 0..<42 {
            let button = NSButton(title: "Apply", target: nil, action: nil)
            button.setAccessibilityIdentifier("duplicate")
            root.addSubview(button)
        }
        let host = try AppKitHost(root)
        defer { host.close() }
        let error = try failure { try host.getByRole(.button, name: "Apply") }
        #expect(error.candidates.count == 5)
        #expect(error.candidates.allSatisfy { $0.suggestedQuery == nil })
        #expect(!error.description.contains("PRIVATE"))
        let wrongRole = try failure { try host.getByRole(.button, name: "Account") }
        #expect(wrongRole.candidates.first?.role == "AXTextField")
        #expect(wrongRole.candidates.first?.name == "Account")
        #expect(wrongRole.candidates.dropFirst().first?.role == "AXButton")
        let json = String(decoding: try JSONEncoder().encode(wrongRole.candidates), as: UTF8.self)
        #expect(!json.contains("PRIVATE"))
    }

    private func failure(_ query: () throws -> Element) throws -> AppKitTestError {
        do {
            _ = try query()
        } catch let error as AppKitTestError { return error }
        throw UnexpectedSuccess()
    }

    private struct UnexpectedSuccess: Error {}
}
