import AppKit
import AppKitTesting
import Testing

@MainActor
struct NameTests {
    @Test func traversalDistinguishesAnAncestorCycleFromARepeatedChild() throws {
        let root = Group()
        let first = try AppKitHost(root)
        defer { first.close() }
        let button = NSButton(title: "Shuffle", target: nil, action: nil)
        root.addSubview(button)
        let cell = try #require(button.cell)
        root.exposed = [cell, cell]
        try first.requireCompleteTree()
        #expect(try first.getByRole(.button).name == "Shuffle")
        root.exposed = [root]
        defer { root.exposed = [] }
        expectFailure(.unsupported) { try first.requireCompleteTree() }
    }

    @Test func namesMustBePresentEvenOnDisabledControlsAndWithoutTextLeaks() throws {
        let valid = NSTextField(string: "secret")
        let caption = NSTextField(labelWithString: "First name")
        valid.setAccessibilityTitleUIElement(caption)
        let missing = NSTextField(string: "address")
        missing.isEnabled = false
        missing.placeholderString = "Email"
        missing.setAccessibilityIdentifier("billing")
        let blank = NSTextField(string: "token")
        blank.setAccessibilityLabel("  \n")
        let host = try AppKitHost(NSStackView(views: [valid, caption, missing, blank]))
        defer { host.close() }
        do {
            try host.requireAccessibleNames(for: .textField)
            Issue.record("Unnamed controls passed")
        } catch let error as AppKitTestError {
            #expect(error.reason == .unlabeled)
            #expect(error.candidates.count == 2)
            #expect(error.candidates.contains { $0.identifier == "billing" && !$0.isEnabled })
            #expect(!error.description.contains("address"))
            #expect(!error.description.contains("token"))
        }
        blank.setAccessibilityLabel("Key")
        missing.setAccessibilityLabel("Email")
        try host.requireAccessibleNames(for: .textField)
        expectFailure(.missing) { try host.requireAccessibleNames(for: .button) }
    }

    @Test func nameChecksCanUseAScopeAndRefuseAnIncompleteHierarchy() throws {
        let root = NSView()
        let group = NSView()
        group.setAccessibilityRole(.group)
        group.setAccessibilityElement(true)
        group.setAccessibilityLabel("Settings")
        group.addSubview(NSButton(title: "Save", target: nil, action: nil))
        root.addSubview(group)
        let opaque = NSSearchField()
        root.addSubview(opaque)
        let host = try AppKitHost(root)
        defer { host.close() }
        let settings = try host.getByRole(.group, name: "Settings")
        try host.requireAccessibleNames(for: .button, within: settings)
        if try host.snapshot().contains(where: { $0.omittedChildren > 0 }) {
            expectFailure(.unsupported) { try host.requireAccessibleNames(for: .button) }
        }
        group.isHidden = true
        expectFailure(.stale) { try host.requireAccessibleNames(for: .button, within: settings) }
    }

    @Test func detectsCyclesUnderIgnoredContainers() throws {
        let a = Group()
        let b = Group()
        a.addSubview(b)
        a.exposed = [b]
        b.exposed = [a]
        defer {
            a.exposed = []
            b.exposed = []
        }
        let host = try AppKitHost(a)
        defer { host.close() }
        expectFailure(.unsupported) { try host.requireCompleteTree() }
    }
}

private final class Group: NSView {
    var exposed: [Any] = []
    override func accessibilityChildren() -> [Any]? { exposed }
}
