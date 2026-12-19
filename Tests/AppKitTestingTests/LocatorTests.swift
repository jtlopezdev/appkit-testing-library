import AppKit
import AppKitTesting
import Testing

@MainActor
struct LocatorTests {
    @Test func textAreaCapturesOneNamedDocumentRegardlessOfEditability() throws {
        let root = NSView()
        let document = NSTextView(frame: .zero)
        document.isEditable = false
        document.string = "Kept text"
        document.setAccessibilityLabel("Document")
        root.addSubview(document)
        let field = NSTextField()
        field.setAccessibilityLabel("Document")
        root.addSubview(field)
        let host = try AppKitHost(root)
        defer { host.close() }

        let original = try host.textArea("Document")
        #expect(original.atLookup.isEditable == false)
        #expect(original.atLookup.value == "Kept text")
        expectFailure(.missing) { _ = try host.textArea("document") }
        let replacement = NSTextView(frame: .zero)
        replacement.setAccessibilityLabel("Document")
        root.addSubview(replacement)
        expectFailure(.ambiguous) { _ = try host.textArea("Document") }
        document.removeFromSuperview()
        expectFailure(.stale) { _ = try original.isFocused }
        #expect(try host.textArea("Document").atLookup.isEditable == true)
    }

    @Test func checkboxStateAndFocusAreAccessibleWithoutExposingFieldValues() throws {
        let box = NSButton(checkboxWithTitle: "Publish", target: nil, action: nil)
        let field = NSTextField(string: "private address")
        field.setAccessibilityLabel("Destination")
        let host = try AppKitHost(NSStackView(views: [box, field]))
        defer { host.close() }
        let publish = host.byRole(.checkBox, name: "Publish")
        let old = try publish.exactlyOne()
        #expect(old.atLookup.checkState == .off)
        try old.press()
        #expect(try publish.read().checkState == .on)
        #expect(box.state == .on)
        box.allowsMixedState = true
        box.state = .mixed
        #expect(try publish.read().checkState == .mixed)
        #expect(old.atLookup.checkState == .off)
        let destination = host.byRole(.textField)
        let before = try destination.exactlyOne()
        #expect(before.atLookup.checkState == nil)
        #expect(!before.atLookup.isFocused)
        try before.focus()
        #expect(try destination.read().isFocused)
        #expect(!before.atLookup.isFocused)
        let tree = try host.snapshot()
        #expect(tree.first { $0.name == "Destination" }?.isFocused == true)
        #expect(tree.first { $0.name == "Publish" }?.checkState == .mixed)
        let debug = try host.debugTree()
        #expect(debug.contains("[mixed]"))
        #expect(debug.contains("[focused]"))
        #expect(!debug.contains("private address"))
    }

    @Test func checkStatesCompareDirectlyWithAppKitAndKeepTheirSerializedNames() throws {
        let box = NSButton(checkboxWithTitle: "Publish", target: nil, action: nil)
        box.allowsMixedState = true
        let host = try AppKitHost(box)
        defer { host.close() }
        let publish = host.byRole(.checkBox, name: "Publish")
        for (state, name) in [(NSControl.StateValue.off, "off"), (.on, "on"), (.mixed, "mixed")] {
            box.state = state
            let observed: NSControl.StateValue? = try publish.read().checkState
            #expect(observed == box.state)
            let snapshot = try #require(try host.snapshot().first)
            let data = try JSONEncoder().encode(snapshot)
            let fields = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
            #expect(fields["checkState"] as? String == name)
            let decoded = try JSONDecoder().decode(AccessibilitySnapshot.self, from: data)
            #expect(decoded.checkState == box.state)
        }
    }

    @Test func unavailableOrUnrelatedNumbersNeverBecomeCheckStates() throws {
        let hidden = RestrictedCheckbox(checkboxWithTitle: "Pin", target: nil, action: nil)
        let field = NSTextField(string: "1")
        let radio = NSButton(radioButtonWithTitle: "Small", target: nil, action: nil)
        radio.state = .on
        let host = try AppKitHost(NSStackView(views: [hidden, field, radio]))
        defer { host.close() }
        #expect(try host.byRole(.checkBox).read().checkState == nil)
        #expect(try host.byRole(.textField).read().checkState == nil)
        #expect(try host.byRole(.radioButton).read().checkState == .on)
        #expect(try !host.debugTree().contains("[off]"))
    }

    @Test func relativeFiltersSelectRepeatedGroupsAndAreRecheckedBeforeActing() throws {
        let ada = group("Ada")
        let grace = group("Grace")
        let host = try AppKitHost(NSStackView(views: [ada, grace]))
        defer { host.close() }
        let row = host.byRole(.group).withChild(.staticText, name: "Ada").withChild(.checkBox, name: "Edit")
        let first = try row.exactlyOne()
        let edit = try host.byRole(.checkBox, name: "Edit", within: first).exactlyOne()
        #expect(try row.all().count == 1)
        #expect(try host.byRole(.group).withChild(.staticText, name: "Nobody").atMostOne() == nil)
        #expect(try host.byRole(.group).withChild(.group).all().isEmpty)
        let label = try #require(ada.subviews.first as? NSTextField)
        label.stringValue = "Lin"
        #expect(try row.atMostOne() == nil)
        expectFailure(.stale) { try edit.press() }
        #expect(try host.byRole(.checkBox).oneOrMore().allSatisfy { $0.atLookup.checkState == .off })
        label.stringValue = "Grace"
        let both = host.byRole(.group).withChild(.staticText, name: "Grace")
        #expect(try both.all().count == 2)
        expectFailure(.ambiguous) { _ = try both.atMostOne() }
        #expect(expectFailure(.missing) { _ = try row.exactlyOne() }.contains("Ada"))
    }

    @Test func aLocatorCanFindAReplacementWhileAnOldHandleCannotActOnIt() throws {
        let original = NSButton(checkboxWithTitle: "Pin", target: nil, action: nil)
        let root = NSView()
        root.addSubview(original)
        let host = try AppKitHost(root)
        defer { host.close() }
        let pin = host.byRole(.checkBox, name: "Pin")
        let old = try pin.exactlyOne()
        original.removeFromSuperview()
        let replacement = NSButton(checkboxWithTitle: "Pin", target: nil, action: nil)
        root.addSubview(replacement)
        expectFailure(.stale) { try old.press() }
        #expect(replacement.state == .off)
        try pin.exactlyOne().press()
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
        #expect(try editingAda.atMostOne() == nil)
        let actual = try rows.withChild(.staticText, name: "Ada").exactlyOne()
        #expect(try host.byRole(.checkBox, name: "Edit", within: actual).atMostOne() == nil)
        #expect(try rows.withDescendant(.staticText, name: "Ada").all().count == 2)
        #expect(try host.byRole(.checkBox).read().checkState == .off)
    }

    @Test func editableWaitRequiresEnabledFieldsButSupportsStockTextViews() async throws {
        let field = NSTextField(string: "")
        field.isEnabled = false
        let editor = NSTextView()
        let host = try AppKitHost(NSStackView(views: [field, editor]))
        defer { host.close() }
        let input = host.byRole(.textField)
        #expect(try input.read().isEditable == true)
        do {
            _ = try await input.wait(timeout: .zero, until: \.isEligibleForEditing)
            Issue.record("A disabled field was offered for editing.")
        } catch let error as AppKitTestError {
            #expect(error.reason == .timedOut)
        }
        try await host.byRole(.textArea).wait(timeout: .zero, until: \.isEligibleForEditing).focus()
        #expect(try host.byRole(.textArea).read().isFocused)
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
