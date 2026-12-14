import AppKit
import AppKitTesting
import Testing

@MainActor
@discardableResult
func expectFailure(
    _ reason: AppKitTestError.Reason, sourceLocation: SourceLocation = #_sourceLocation,
    _ body: () throws -> Void
) -> String {
    do {
        try body()
        Issue.record("Expected \(reason)", sourceLocation: sourceLocation)
    } catch let failure as AppKitTestError {
        #expect(failure.reason == reason, "\(failure)", sourceLocation: sourceLocation)
        return failure.description
    } catch {
        Issue.record(error, sourceLocation: sourceLocation)
    }
    return ""
}

@MainActor
@Suite(.serialized)
struct TreeTests {
    @Test func duplicateLabelsNeedScopeOrIdentifier() throws {
        let footer = group("Footer")
        let toolbar = group("Toolbar")
        for item in [toolbar, footer] {
            let save = NSButton(title: "Save", target: nil, action: nil)
            save.setAccessibilityIdentifier(item.accessibilityLabel())
            item.addSubview(save)
        }
        let root = NSView()
        root.addSubview(toolbar)
        root.addSubview(footer)
        let host = try AppKitHost(root)
        defer { host.close() }

        let matches = try host.getAllByRole(.button, name: "Save")
        #expect(Set(matches.compactMap(\.identifier)) == ["Toolbar", "Footer"])
        let area = try host.getByRole(.group, name: "Footer")
        let button = try host.getByRole(.button, name: "Save", within: area)
        #expect(button.identifier == "Footer")
        #expect(try host.getByRole(.button, identifier: "Toolbar").name == "Save")
        #expect(try host.queryByRole(.group, name: "Footer", within: area) == nil)

        let message = expectFailure(.ambiguous) { _ = try host.queryByRole(.button, name: "Save") }
        #expect(message.contains("2"))
        #expect(message.contains("within"))
        #expect(message.contains("Footer"))
        expectFailure(.ambiguous) { _ = try host.getByRole(.button) }
        expectFailure(.missing) { _ = try host.getAllByRole(.checkBox) }
    }

    @Test func hiddenAncestorsAndHiddenRootsAreExcluded() throws {
        let row = NSView()
        let root = NSView()
        row.addSubview(NSButton(title: "Remove", target: nil, action: nil))
        root.addSubview(row)
        let host = try AppKitHost(root)
        defer { host.close() }
        _ = try host.getByRole(.button, name: "Remove")
        row.isHidden = true
        #expect(try host.queryByRole(.button) == nil)
        row.isHidden = false
        root.isHidden = true
        #expect(try host.queryByRole(.button) == nil)
    }

    @Test func followsVirtualAccessibilityChildrenInsteadOfWalkingSubviews() throws {
        let root = group("Receipt")
        root.addSubview(NSButton(title: "Decoy", target: nil, action: nil))
        let approve = NSAccessibilityElement()
        approve.setAccessibilityRole(.button)
        approve.setAccessibilityLabel("Approve")
        approve.setAccessibilityParent(root)
        root.setAccessibilityChildren([approve, approve])
        let host = try AppKitHost(root)
        defer { host.close() }
        #expect(try host.getByRole(.button).name == "Approve")
        #expect(try host.queryByRole(.button, name: "Decoy") == nil)
        let snapshot = try host.snapshot()
        #expect(snapshot.first?.children.first?.role == "AXButton")
        let data = try JSONEncoder().encode(snapshot)
        #expect(try JSONDecoder().decode([AccessibilitySnapshot].self, from: data) == snapshot)
        #expect(try host.debugTree().contains("Receipt"))
    }

    @Test func labelAssociationBeatsPlaceholderOrContents() throws {
        let instructions = NSTextField(labelWithString: "Email address")
        let field = NSTextField(string: "private@example.com")
        field.placeholderString = "User"
        field.setAccessibilityTitleUIElement(instructions)
        let unlabeled = NSTextField(string: "secret")
        unlabeled.setAccessibilityIdentifier("Identification")
        let root = NSStackView(views: [instructions, field, unlabeled])
        let host = try AppKitHost(root)
        defer { host.close() }
        #expect(try host.getByRole(.textField, name: "Email address").value == "private@example.com")
        #expect(try host.getByRole(.staticText, name: "Email address").value == "Email address")
        #expect(try host.getByRole(.textField, identifier: "Identification").name == nil)
        for decoy in ["User", "private@example.com", "Identification", "secret"] {
            #expect(try host.queryByRole(.textField, name: decoy) == nil)
        }
    }

    @Test func failureTextOmitsFieldValuesAndSecureContents() throws {
        let field = NSSecureTextField()
        field.stringValue = "PASSWORD"
        field.setAccessibilityLabel("Login")
        let regular = NSTextField(string: "PRIVATE")
        let host = try AppKitHost(NSStackView(views: [field, regular]))
        defer { host.close() }
        let match = try host.getByRole(.textField, name: "Login")
        #expect(match.value == nil)
        let message = expectFailure(.missing) { _ = try host.getByRole(.button, name: "Wrong") }
        #expect(message.contains("Wrong"))
        #expect(message.contains("Login"))
        #expect(message.contains("AXTextField"))
        #expect(!message.contains("0x"))
        let json = String(decoding: try JSONEncoder().encode(host.snapshot()), as: UTF8.self)
        for output in [message, json, try host.debugTree()] {
            #expect(!output.contains("PASSWORD"))
            #expect(!output.contains("PRIVATE"))
        }
    }

    @Test func disabledControlsRemainDiscoverable() throws {
        let check = NSButton(checkboxWithTitle: "Remember", target: nil, action: nil)
        check.isEnabled = false
        let host = try AppKitHost(check)
        defer { host.close() }
        let element = try host.getByRole(.checkBox, name: "Remember")
        #expect(!element.isEnabled)
        #expect(element.value == "0")
        #expect(try host.queryByRole(.checkBox, name: "remember") == nil)
    }

    private func group(_ name: String) -> NSView {
        let view = NSView()
        view.setAccessibilityElement(true)
        view.setAccessibilityRole(.group)
        view.setAccessibilityLabel(name)
        return view
    }
}

extension TreeTests {
    @Test func refusesValuesExcludedByAnAccessibilitySelector() throws {
        let root = NSView()
        let item = ProtectedValue()
        item.setAccessibilityParent(root)
        item.setAccessibilityRole(.textField)
        item.setAccessibilityLabel("Password")
        root.setAccessibilityChildren([item])
        let host = try AppKitHost(root)
        defer { host.close() }
        let match = try host.getByRole(.textField, name: "Password")
        #expect(match.value == nil)
        #expect(item.reads == 0)
    }
}

private final class ProtectedValue: NSAccessibilityElement {
    var reads = 0
    override func isAccessibilitySelectorAllowed(_ selector: Selector) -> Bool {
        selector != #selector(NSAccessibilityProtocol.accessibilityValue)
            && super.isAccessibilitySelectorAllowed(selector)
    }
    override func accessibilityValue() -> Any? {
        reads += 1
        return "classified"
    }
}

extension TreeTests {
    @Test func aCustomGroupWithOpaqueChildrenFailsExplicitly() throws {
        let host = try AppKitHost(UnsupportedGroup())
        defer { host.close() }
        expectFailure(.unsupported) { _ = try host.queryByRole(.button) }
    }

    @Test func aCycleDoesNotDuplicateAnAccessibleObjectOrLoop() throws {
        let group = CyclicGroup()
        group.setAccessibilityElement(true)
        group.setAccessibilityRole(.group)
        let host = try AppKitHost(group)
        defer { host.close() }
        #expect(try host.getAllByRole(.group).count == 1)
    }
}

private final class UnsupportedGroup: NSView {
    override func accessibilityChildren() -> [Any]? { [NSObject()] }
}

private final class CyclicGroup: NSView {
    override func accessibilityChildren() -> [Any]? { [self] }
}

extension TreeTests {
    @Test func ownersCanDisableAnOtherwiseEnabledCellForAccessibility() throws {
        let button = NSButton(checkboxWithTitle: "Pin", target: nil, action: nil)
        button.setAccessibilityEnabled(false)
        let host = try AppKitHost(button)
        defer { host.close() }
        let match = try host.getByRole(.checkBox, name: "Pin")
        #expect(!match.isEnabled)
        let message = expectFailure(.disabled) { try match.press() }
        #expect(message.contains("Pin"))
        #expect(button.state == .off)
    }

    @Test func aDeniedNameAndIdentifierAreNeitherReadNorShownInDiagnostics() throws {
        let root = NSView()
        let item = PrivateMetadata()
        item.setAccessibilityRole(.button)
        item.setAccessibilityParent(root)
        root.setAccessibilityChildren([item])
        let host = try AppKitHost(root)
        defer { host.close() }
        let match = try host.getByRole(.button)
        #expect(match.name == nil)
        #expect(match.identifier == nil)
        #expect(try !host.debugTree().contains("redact"))
        #expect(item.reads == 0)
    }

    @Test func errorTreesAreBoundedWhileExplicitDumpsRemainComplete() throws {
        let root = NSView()
        for index in 0..<65 {
            root.addSubview(NSButton(title: "Button \(index)", target: nil, action: nil))
        }
        let host = try AppKitHost(root)
        defer { host.close() }
        let error = expectFailure(.ambiguous) { _ = try host.getByRole(.button) }
        #expect(error.contains("65 matches"))
        #expect(error.contains("debugTree"))
        #expect(error.split(separator: "\n").count < 40)
        #expect(try host.debugTree().split(separator: "\n").count == 65)
    }
}

private final class PrivateMetadata: NSAccessibilityElement {
    var reads = 0
    override func isAccessibilitySelectorAllowed(_ selector: Selector) -> Bool {
        let denied: [Selector] = [
            #selector(NSAccessibilityProtocol.accessibilityLabel),
            #selector(NSAccessibilityProtocol.accessibilityTitle),
            #selector(NSAccessibilityProtocol.accessibilityIdentifier),
        ]
        return !denied.contains(selector) && super.isAccessibilitySelectorAllowed(selector)
    }
    override func accessibilityLabel() -> String? {
        reads += 1
        return "redact label"
    }
    override func accessibilityTitle() -> String? {
        reads += 1
        return "redact title"
    }
    override func accessibilityIdentifier() -> String? {
        reads += 1
        return "redact ID"
    }
}
