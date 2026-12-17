import AppKit
import AppKitTesting
import Testing

@MainActor
struct DiagnosticTests {
    @Test func reflectingAnElementDoesNotExposeTheEditorOrTheFixture() throws {
        let input = NSTextField(string: "synthetic draft")
        input.setAccessibilityLabel("Tag")
        let host = try AppKitHost(input)
        defer { host.close() }
        let tag = try host.byRole(.textField, name: "Tag").exactlyOne()
        var output = ""
        dump(tag, to: &output)
        #expect(output.contains("isFocused"))
        #expect(!output.contains("synthetic draft"))
        #expect(!output.contains("AppKitHost"))
        #expect(!output.contains("NSTextField"))
        #expect(tag.atLookup.value == "synthetic draft")
    }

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
        let error = try failure { try host.byRole(.button, name: title).exactlyOne() }
        #expect(error.reason == .ambiguous)
        #expect(error.candidates.count == 2)
        #expect(error.description.contains("Footer"))
        #expect(error.description.contains("Editor"))
        let editor = try #require(error.candidates.first { $0.snapshot.identifier == identifier })
        #expect(editor.path.contains { $0.contains("Editor") })
        #expect(
            editor.suggestedQuery
                == "try host.byRole(.button, name: \(title.debugDescription), identifier: \(identifier.debugDescription)).exactlyOne()"
        )
        let footer = try #require(error.candidates.first { $0.snapshot.identifier == nil })
        #expect(
            footer.suggestedQuery
                == "try host.byRole(.button, name: \(title.debugDescription), within: host.byRole(.group, name: \"Footer\").exactlyOne()).exactlyOne()"
        )
        let bytes = try JSONEncoder().encode(error.candidates)
        #expect(try JSONDecoder().decode([AppKitTestError.Candidate].self, from: bytes) == error.candidates)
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
        let error = try failure { try host.byRole(.button, name: "Apply").exactlyOne() }
        #expect(error.candidates.count == 5)
        #expect(error.candidates.allSatisfy { $0.suggestedQuery == nil })
        #expect(!error.description.contains("PRIVATE"))
        let wrongRole = try failure { try host.byRole(.button, name: "Account").exactlyOne() }
        #expect(wrongRole.candidates.first?.snapshot.role == .textField)
        #expect(wrongRole.candidates.first?.snapshot.name == "Account")
        #expect(wrongRole.candidates.dropFirst().first?.snapshot.role == .button)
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
        let reader = try host.byRole(.group, name: "Reader").exactlyOne()
        let error = try failure { try host.byRole(.button, name: "Share").exactlyOne() }
        try #require(error.reason == .ambiguous && error.candidates.count == 2)
        expectFailure(.unsupported) {
            _ = try host.byRole(.button, name: "Share", within: reader).exactlyOne()
        }
        #expect(error.candidates.allSatisfy { $0.suggestedQuery == nil })
        #expect(error.candidates.allSatisfy { $0.path.isEmpty })

        // The flat identifier can still be verified without group membership.
        other.setAccessibilityIdentifier("other")
        let flat = try failure { try host.byRole(.button, name: "Share").exactlyOne() }
        let byID = try #require(flat.candidates.first { $0.snapshot.identifier == "other" })
        #expect(
            byID.suggestedQuery
                == #"try host.byRole(.button, name: "Share", identifier: "other").exactlyOne()"#)
        #expect(try host.byRole(.button, name: "Share", identifier: "other").read().isEnabled)
        other.setAccessibilityIdentifier(nil)

        // Reusing a child twice in its own group still has a single parent.
        second.setAccessibilityChildren([b, b])
        try host.requireCompleteTree()
        let repaired = try failure { try host.byRole(.button, name: "Share").exactlyOne() }
        #expect(repaired.candidates.count == 2)
        #expect(repaired.candidates.allSatisfy { $0.suggestedQuery?.contains("within:") == true })
        #expect(try host.byRole(.button, name: "Share", within: reader).read().isEnabled)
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
        let resolved = try host.byRole(.button, name: "Updates", subrole: .switch).exactlyOne()
        let duplicates = try failure { try host.byRole(.button, name: "Updates").exactlyOne() }
        let item = try #require(duplicates.candidates.first { $0.snapshot.checkState == .off })
        #expect(item.snapshot.role == .button)
        #expect(item.snapshot.subrole == .switch)
        let tree = try host.snapshot()
        #expect(tree.contains { $0.role == .button && $0.subrole == .switch })
        let data = try JSONEncoder().encode(item)
        let encoded = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let snapshot = try #require(encoded["snapshot"] as? [String: Any])
        #expect(snapshot["role"] as? String == NSAccessibility.Role.button.rawValue)
        #expect(snapshot["subrole"] as? String == NSAccessibility.Subrole.switch.rawValue)
        #expect(
            item.suggestedQuery
                == #"try host.byRole(.button, name: "Updates", subrole: .switch).exactlyOne()"#)
        try resolved.press()
        #expect(toggle.state == .on && button.state == .off)

        let second = NSSwitch()
        second.setAccessibilityLabel("Updates")
        root.addSubview(second)
        let sameKind = try failure { try host.byRole(.button, name: "Updates").exactlyOne() }
        let pref = try #require(sameKind.candidates.first { $0.snapshot.identifier == "pref" })
        #expect(
            pref.suggestedQuery
                == #"try host.byRole(.button, name: "Updates", identifier: "pref").exactlyOne()"#)
        expectFailure(.ambiguous) { try resolved.press() }
        #expect(toggle.state == .on && second.state == .off)
        try host.checkIsolation()
    }

    @Test func aCandidateShowsOnlyItsOwnStateAndCountsSkippedChildren() async throws {
        let group = NSView()
        group.setAccessibilityElement(true)
        group.setAccessibilityRole(.group)
        group.setAccessibilityLabel("Settings")
        let toggle = CountingCheckbox(checkboxWithTitle: "Notifications", target: nil, action: nil)
        group.addSubview(toggle)
        let host = try AppKitHost(group)
        defer { host.close() }
        let settings = host.byRole(.group, name: "Settings")
        toggle.reads = 0
        let error = await #expect(throws: AppKitTestError.self) {
            try await settings.requireAbsence(for: .zero, maximumSampleGap: nil)
        }
        #expect(error?.reason == .unexpectedMatch)
        let candidate = try #require(error?.candidates.first)
        #expect(candidate.snapshot.role == .group)
        #expect(candidate.snapshot.name == "Settings")
        #expect(candidate.snapshot.children.isEmpty)
        #expect(candidate.snapshot.omittedChildren == 1)
        #expect(toggle.reads == 0)
        let full = try #require(try host.snapshot().first)
        #expect(full.omittedChildren == 0)
        #expect(full.children.first?.checkState == .off)
        #expect(toggle.reads == 1)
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

private final class CountingCheckbox: NSButton {
    var reads = 0
    override func accessibilityValue() -> Any? {
        reads += 1
        return NSNumber(value: state.rawValue)
    }
}
