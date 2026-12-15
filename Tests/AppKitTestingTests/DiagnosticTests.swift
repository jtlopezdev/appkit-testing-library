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

    @Test func suggestionsNeverDependOnAnUnusableGroupScope() throws {
        let root = NSView()
        let first = NSView()
        let second = NSView()
        let primary = NSButton(title: "Share", target: nil, action: nil)
        let other = NSButton(title: "Share", target: nil, action: nil)
        for (group, name, button) in [(first, "Reader", primary), (second, "Editor", other)] {
            group.setAccessibilityElement(true)
            group.setAccessibilityRole(.group)
            group.setAccessibilityLabel(name)
            group.addSubview(button)
            root.addSubview(group)
        }
        let a = try #require(primary.cell)
        let b = try #require(other.cell)
        root.setAccessibilityChildren([first, second])
        first.setAccessibilityChildren([a])
        second.setAccessibilityChildren([a, b])
        let host = try AppKitHost(root)
        defer { host.close() }
        let reader = try host.getByRole(.group, name: "Reader")
        let error = try failure { try host.getByRole(.button, name: "Share") }
        try #require(error.reason == .ambiguous && error.candidates.count == 2)
        expectFailure(.unsupported) {
            _ = try host.getByRole(.button, name: "Share", within: reader)
        }
        #expect(error.candidates.allSatisfy { $0.suggestedQuery == nil })
        #expect(error.candidates.allSatisfy { $0.path.isEmpty })

        // The flat identifier can still be verified without group membership.
        other.setAccessibilityIdentifier("other")
        let flat = try failure { try host.getByRole(.button, name: "Share") }
        let byID = try #require(flat.candidates.first { $0.identifier == "other" })
        #expect(byID.suggestedQuery == #"try host.getByRole(.button, name: "Share", identifier: "other")"#)
        #expect(try host.getByRole(.button, name: "Share", identifier: "other").isEnabled)
        other.setAccessibilityIdentifier(nil)

        // Reusing a child twice in its own group still has a single parent.
        second.setAccessibilityChildren([b, b])
        try host.requireCompleteTree()
        let repaired = try failure { try host.getByRole(.button, name: "Share") }
        #expect(repaired.candidates.count == 2)
        #expect(repaired.candidates.allSatisfy { $0.suggestedQuery?.contains("within:") == true })
        #expect(try host.getByRole(.button, name: "Share", within: reader).isEnabled)
        try host.checkIsolation()
    }

    @Test func suggestAUniqueSwitchSubroleBeforeAnIdentifier() throws {
        let root = NSView()
        let button = NSButton(title: "Updates", target: nil, action: nil)
        let toggle = NSSwitch()
        toggle.setAccessibilityLabel("Updates")
        toggle.setAccessibilityIdentifier("pref")
        root.addSubview(button)
        root.addSubview(toggle)
        let host = try AppKitHost(root)
        defer { host.close() }
        let resolved = try host.getByRole(.button, name: "Updates", subrole: .switch)
        let duplicates = try failure { try host.getByRole(.button, name: "Updates") }
        let item = try #require(duplicates.candidates.first { $0.checkState == .off })
        #expect(item.suggestedQuery == #"try host.getByRole(.button, name: "Updates", subrole: .switch)"#)
        try resolved.press()
        #expect(toggle.state == .on && button.state == .off)

        let second = NSSwitch()
        second.setAccessibilityLabel("Updates")
        root.addSubview(second)
        let sameKind = try failure { try host.getByRole(.button, name: "Updates") }
        let pref = try #require(sameKind.candidates.first { $0.identifier == "pref" })
        #expect(pref.suggestedQuery == #"try host.getByRole(.button, name: "Updates", identifier: "pref")"#)
        expectFailure(.ambiguous) { try resolved.press() }
        #expect(toggle.state == .on && second.state == .off)
        try host.checkIsolation()
    }

    private func failure(_ query: () throws -> Element) throws -> AppKitTestError {
        do {
            _ = try query()
        } catch let error as AppKitTestError { return error }
        throw UnexpectedSuccess()
    }

    private struct UnexpectedSuccess: Error {}
}
