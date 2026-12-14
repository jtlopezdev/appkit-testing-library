import AppKit
import AppKitTesting
import Testing

@MainActor
struct LocatorTests {
    @Test func checkboxStateAndFocusAreAccessibleWithoutExposingFieldValues() throws {
        let box = NSButton(checkboxWithTitle: "Publish", target: nil, action: nil)
        let field = NSTextField(string: "private address")
        field.setAccessibilityLabel("Destination")
        let host = try AppKitHost(NSStackView(views: [box, field]))
        defer { host.close() }
        let publish = host.byRole(.checkBox, name: "Publish")
        let old = try publish.get()
        #expect(old.checkState == .off)
        try old.press()
        #expect(try publish.get().checkState == .on)
        #expect(box.state == .on)
        box.allowsMixedState = true
        box.state = .mixed
        #expect(try publish.get().checkState == .mixed)
        #expect(old.checkState == .off)
        let destination = host.byRole(.textField)
        let before = try destination.get()
        #expect(before.checkState == nil)
        #expect(!before.isFocused)
        try before.focus()
        #expect(try destination.get().isFocused)
        #expect(!before.isFocused)
        let tree = try host.snapshot()
        #expect(tree.first { $0.name == "Destination" }?.isFocused == true)
        #expect(tree.first { $0.name == "Publish" }?.checkState == .mixed)
        let debug = try host.debugTree()
        #expect(debug.contains("[mixed]"))
        #expect(debug.contains("[focused]"))
        #expect(!debug.contains("private address"))
    }

    @Test func unavailableOrUnrelatedNumbersNeverBecomeCheckStates() throws {
        let hidden = RestrictedCheckbox(checkboxWithTitle: "Pin", target: nil, action: nil)
        let field = NSTextField(string: "1")
        let radio = NSButton(radioButtonWithTitle: "Small", target: nil, action: nil)
        radio.state = .on
        let host = try AppKitHost(NSStackView(views: [hidden, field, radio]))
        defer { host.close() }
        #expect(try host.getByRole(.checkBox).checkState == nil)
        #expect(try host.getByRole(.textField).checkState == nil)
        #expect(try host.getByRole(.radioButton).checkState == .on)
        #expect(try !host.debugTree().contains("[off]"))
    }

    @Test func relativeFiltersSelectRepeatedGroupsAndAreRecheckedBeforeActing() throws {
        let ada = group("Ada")
        let grace = group("Grace")
        let host = try AppKitHost(NSStackView(views: [ada, grace]))
        defer { host.close() }
        let row = host.byRole(.group).withChild(.staticText, name: "Ada").withChild(.checkBox, name: "Edit")
        let first = try row.get()
        let edit = try host.byRole(.checkBox, name: "Edit", within: first).get()
        #expect(try row.all().count == 1)
        #expect(try host.byRole(.group).withChild(.staticText, name: "Nobody").query() == nil)
        #expect(try host.byRole(.group).withChild(.group).all().isEmpty)
        let label = try #require(ada.subviews.first as? NSTextField)
        label.stringValue = "Lin"
        #expect(try row.query() == nil)
        expectFailure(.stale) { try edit.press() }
        #expect(try host.getAllByRole(.checkBox).allSatisfy { $0.checkState == .off })
        label.stringValue = "Grace"
        let both = host.byRole(.group).withChild(.staticText, name: "Grace")
        #expect(try both.all().count == 2)
        expectFailure(.ambiguous) { _ = try both.query() }
        #expect(expectFailure(.missing) { _ = try row.get() }.contains("Ada"))
    }

    @Test func aLocatorCanFindAReplacementWhileAnOldHandleCannotActOnIt() throws {
        let original = NSButton(checkboxWithTitle: "Pin", target: nil, action: nil)
        let root = NSView()
        root.addSubview(original)
        let host = try AppKitHost(root)
        defer { host.close() }
        let pin = host.byRole(.checkBox, name: "Pin")
        let old = try pin.get()
        original.removeFromSuperview()
        let replacement = NSButton(checkboxWithTitle: "Pin", target: nil, action: nil)
        root.addSubview(replacement)
        expectFailure(.stale) { try old.press() }
        #expect(replacement.state == .off)
        try pin.get().press()
        #expect(replacement.state == .on)
        #expect(original.state == .off)
    }

    @Test func rowConstraintsCannotCombineALabelAndActionFromDifferentGroups() throws {
        let ada = group("Ada")
        ada.subviews.last?.removeFromSuperview()
        let grace = group("Grace")
        let list = NSStackView(views: [ada, grace])
        list.setAccessibilityElement(true)
        list.setAccessibilityRole(.group)
        list.setAccessibilityLabel("Team")
        let host = try AppKitHost(list)
        defer { host.close() }
        let rows = host.byRole(.group)
        let editingAda = rows.withChild(.staticText, name: "Ada").withChild(.checkBox, name: "Edit")
        #expect(try editingAda.query() == nil)
        let actual = try rows.withChild(.staticText, name: "Ada").get()
        #expect(try host.queryByRole(.checkBox, name: "Edit", within: actual) == nil)
        #expect(try rows.withDescendant(.staticText, name: "Ada").all().count == 2)
        #expect(try host.getByRole(.checkBox).checkState == .off)
    }

    @Test func editableWaitRequiresEnabledFieldsButSupportsStockTextViews() async throws {
        let field = NSTextField(string: "")
        field.isEnabled = false
        let editor = NSTextView()
        let host = try AppKitHost(NSStackView(views: [field, editor]))
        defer { host.close() }
        let input = host.byRole(.textField)
        #expect(try input.get().isEditable == true)
        do {
            _ = try await input.wait(for: .editable, timeout: .zero)
            Issue.record("A disabled field was offered for editing.")
        } catch let error as AppKitTestError {
            #expect(error.reason == .timedOut)
        }
        try await host.byRole(.textArea).wait(for: .editable, timeout: .zero).focus()
        #expect(try host.getByRole(.textArea).isFocused)
    }

    private func group(_ text: String) -> NSView {
        let group = NSView()
        group.setAccessibilityElement(true)
        group.setAccessibilityRole(.group)
        group.addSubview(NSTextField(labelWithString: text))
        group.addSubview(NSButton(checkboxWithTitle: "Edit", target: nil, action: nil))
        return group
    }
}

private final class RestrictedCheckbox: NSButton {
    override func isAccessibilitySelectorAllowed(_ selector: Selector) -> Bool {
        selector != #selector(NSAccessibilityProtocol.accessibilityValue)
            && super.isAccessibilitySelectorAllowed(selector)
    }
}
