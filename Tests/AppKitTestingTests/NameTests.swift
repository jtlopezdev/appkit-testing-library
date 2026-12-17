import AppKit
import AppKitTesting
import Testing

@MainActor
struct NameTests {
    @Test func theFinalAssociationCheckCannotMoveTheCaptionOutOfScope() throws {
        let source = NSView()
        let destination = NSView()
        let label = NSTextField(labelWithString: "Account")
        let field = RecheckingField(string: "")
        field.setAccessibilityTitleUIElement(label)
        source.addSubview(label)
        source.addSubview(field)
        source.setAccessibilityChildren([try #require(field.cell)])
        let first = try AppKitHost(source)
        let second = try AppKitHost(destination)
        defer {
            first.close()
            second.close()
        }
        #expect(try first.byRole(.textField).read().name == "Account")
        field.reads = 0
        field.onSecondRead = { destination.addSubview(label) }
        expectFailure(.stale) { _ = try first.byRole(.textField).exactlyOne() }
        #expect(label.window === destination.window)
        #expect(try first.byRole(.textField).read().name == nil)
        try first.checkIsolation()
        try second.checkIsolation()
    }

    @Test func movingACaptionToAnotherWindowInvalidatesTheNamedField() throws {
        let local = NSView()
        let other = NSView()
        let field = NSTextField(string: "")
        let caption = CountingCaption(labelWithString: "Delivery instructions")
        field.setAccessibilityTitleUIElement(caption)
        local.addSubview(field)
        local.addSubview(caption)
        let host = try AppKitHost(local)
        let second = try AppKitHost(other)
        defer {
            host.close()
            second.close()
        }
        let named = try host.byRole(.textField, name: "Delivery instructions").exactlyOne()
        other.addSubview(caption)
        try #require(field.accessibilityTitleUIElement() as? NSView === caption)
        try #require(field.window !== caption.window)
        caption.reads = 0
        #expect(try host.byRole(.textField).read().name == nil)
        #expect(try !host.debugTree().contains("Delivery instructions"))
        expectFailure(.unlabeled) { try host.requireAccessibleNames(for: .textField) }
        expectFailure(.stale) { try named.focus() }
        #expect(field.currentEditor() == nil)
        #expect(caption.reads == 0)
        try host.checkIsolation()
        try second.checkIsolation()
    }

    @Test func aVirtualCaptionMustStillBelongToTheHostedContent() throws {
        let local = NSView()
        let other = NSView()
        let host = try AppKitHost(local)
        let second = try AppKitHost(other)
        defer {
            host.close()
            second.close()
        }
        let title = NSAccessibilityElement()
        title.setAccessibilityRole(.staticText)
        title.setAccessibilityValue("Billing")
        title.setAccessibilityParent(local)
        let field = NSTextField(string: "")
        field.setAccessibilityTitleUIElement(title)
        local.addSubview(field)
        #expect(try host.byRole(.textField).read().name == "Billing")
        title.setAccessibilityParent(other)
        #expect(try host.byRole(.textField).read().name == nil)
        #expect(try !host.debugTree().contains("Billing"))
        try host.checkIsolation()
        try second.checkIsolation()
    }

    @Test func aLinkedCaptionCannotLeaveTheHostDuringItsLabelRead() throws {
        let root = NSView()
        let other = NSView()
        let field = NSTextField(string: "")
        let caption = CountingCaption(labelWithString: "Delivery instructions")
        field.setAccessibilityTitleUIElement(caption)
        root.addSubview(field)
        root.addSubview(caption)
        root.setAccessibilityChildren([try #require(field.cell)])
        let host = try AppKitHost(root)
        let second = try AppKitHost(other)
        defer {
            host.close()
            second.close()
        }
        let named = try host.byRole(.textField, name: "Delivery instructions").exactlyOne()
        caption.onRead = { other.addSubview(caption) }
        expectFailure(.stale) { try named.focus() }
        #expect(caption.window === other.window)
        #expect(field.currentEditor() == nil)
        #expect(try host.byRole(.textField).read().name == nil)
        root.addSubview(caption)
        caption.onRead = { other.addSubview(caption) }
        expectFailure(.stale) { _ = try host.byRole(.textField).exactlyOne() }
        try host.checkIsolation()
        try second.checkIsolation()
    }

    @Test func aWindowCannotSupplyAnotherWindowsFieldName() throws {
        let field = NSTextField(string: "")
        let root = NSView()
        let host = try AppKitHost(field)
        let second = try AppKitHost(root)
        defer {
            host.close()
            second.close()
        }
        let remote = try #require(root.window)
        remote.title = "Another order"
        field.setAccessibilityTitleUIElement(remote)
        #expect(try host.byRole(.textField).read().name == nil)
        #expect(try !host.debugTree().contains("Another order"))
        try host.checkIsolation()
        try second.checkIsolation()
    }

    @Test func aHiddenOrDetachedCaptionCellCannotNameALocalField() throws {
        let root = NSView()
        let group = NSView()
        let field = NSTextField(string: "")
        let caption = NSTextField(labelWithString: "Address line")
        root.addSubview(group)
        root.addSubview(field)
        group.addSubview(caption)
        let cell = try #require(caption.cell)
        field.setAccessibilityTitleUIElement(cell)
        let host = try AppKitHost(root)
        defer { host.close() }
        let fields = host.byRole(.textField)
        try #require(try fields.read().name == "Address line")
        group.isHidden = true
        #expect(try fields.read().name == nil)
        group.isHidden = false
        #expect(try fields.read().name == "Address line")
        caption.removeFromSuperview()
        #expect(try fields.read().name == nil)
        cell.controlView = nil
        try #require(cell.controlView == nil)
        #expect(try fields.read().name == nil)
        try host.checkIsolation()
    }

    @Test func aFieldCannotBorrowNewInputAsItsAccessibleName() throws {
        let target = NSTextField(string: "")
        let source = NSTextField(string: "private reference")
        target.setAccessibilityIdentifier("target")
        target.setAccessibilityTitleUIElement(source)
        let host = try AppKitHost(NSStackView(views: [target, source]))
        defer { host.close() }
        #expect(try host.byRole(.textField, identifier: "target").read().name == nil)
        #expect(try !host.debugTree().contains("private reference"))
        try host.checkIsolation()
    }

    @Test func aMistakenStaticRoleCannotPublishEditableContentsAsNames() throws {
        let root = NSView()
        let field = NSTextField(string: "reference number")
        let editor = NSTextView()
        editor.string = "draft contents"
        let consumer = NSTextField(string: "")
        let fieldCell = try #require(field.cell)
        fieldCell.setAccessibilityRole(.staticText)
        editor.setAccessibilityRole(.staticText)
        consumer.setAccessibilityTitleUIElement(field)
        for view in [field, editor, consumer] { root.addSubview(view) }
        root.setAccessibilityChildren([fieldCell, editor, try #require(consumer.cell)])
        let host = try AppKitHost(root)
        defer { host.close() }
        try #require(field.isEditable && editor.isEditable)
        let labels = try host.byRole(.staticText).oneOrMore()
        try #require(labels.count == 2)
        #expect(labels.compactMap(\.atLookup.name).isEmpty)
        #expect(try host.byRole(.textField).read().name == nil)
        let json = String(decoding: try JSONEncoder().encode(host.snapshot()), as: UTF8.self)
        let failure = expectFailure(.missing) { _ = try host.byRole(.button).exactlyOne() }
        for line in [json, failure, try host.debugTree()] {
            #expect(!line.contains("reference number"))
            #expect(!line.contains("draft contents"))
        }
        try host.checkIsolation()
    }

    @Test func aLocalStaticCaptionCanExposeItsTextOnlyThroughItsCell() throws {
        let field = NSTextField(string: "")
        let caption = CellCaption(labelWithString: "Postal code")
        field.setAccessibilityTitleUIElement(caption)
        let host = try AppKitHost(NSStackView(views: [caption, field]))
        defer { host.close() }
        #expect(try host.byRole(.textField).read().name == "Postal code")
        caption.deny = true
        #expect(try host.byRole(.textField).read().name == nil)
        try host.checkIsolation()
    }

    @Test func deniedAssociationsAreNeverFollowed() throws {
        let field = DeniedAssociation(string: "")
        let host = try AppKitHost(field)
        defer { host.close() }
        field.reads = 0
        #expect(try host.byRole(.textField).read().name == nil)
        #expect(field.reads == 0)
        try host.checkIsolation()
    }

    @Test func reassociatingACaptionDuringLookupCannotReturnItsOldName() throws {
        let root = NSView()
        let field = NSTextField(string: "")
        let first = CountingCaption(labelWithString: "Delivery instructions")
        let second = NSTextField(labelWithString: "Billing instructions")
        for view in [first, second, field] { root.addSubview(view) }
        field.setAccessibilityTitleUIElement(first)
        root.setAccessibilityChildren([try #require(field.cell)])
        let host = try AppKitHost(root)
        defer { host.close() }
        #expect(try host.byRole(.textField).read().name == "Delivery instructions")
        first.onRead = { field.setAccessibilityTitleUIElement(second) }
        expectFailure(.stale) { _ = try host.byRole(.textField).exactlyOne() }
        #expect(try host.byRole(.textField).read().name == "Billing instructions")
        try host.checkIsolation()
    }

    @Test func traversalDistinguishesAnAncestorCycleFromARepeatedChild() throws {
        let root = Group()
        let first = try AppKitHost(root)
        defer { first.close() }
        let button = NSButton(title: "Shuffle", target: nil, action: nil)
        root.addSubview(button)
        let cell = try #require(button.cell)
        root.exposed = [cell, cell]
        try first.requireCompleteTree()
        #expect(try first.byRole(.button).read().name == "Shuffle")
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
            #expect(
                error.candidates.contains { $0.snapshot.identifier == "billing" && !$0.snapshot.isEnabled })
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
        let settings = try host.byRole(.group, name: "Settings").exactlyOne()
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

private final class RecheckingField: NSTextField {
    var reads = 0
    var onSecondRead: (() -> Void)?
    override func accessibilityTitleUIElement() -> Any? {
        reads += 1
        if reads == 2 {
            let check = onSecondRead
            onSecondRead = nil
            check?()
        }
        return super.accessibilityTitleUIElement()
    }
}

private final class CountingCaption: NSTextField {
    var reads = 0
    var onRead: (() -> Void)?
    override func accessibilityLabel() -> String? {
        reads += 1
        let action = onRead
        onRead = nil
        action?()
        return "Delivery instructions"
    }
}

private final class DeniedAssociation: NSTextField {
    var reads = 0

    override func isAccessibilitySelectorAllowed(_ selector: Selector) -> Bool {
        selector != #selector(NSAccessibilityProtocol.accessibilityTitleUIElement)
            && super.isAccessibilitySelectorAllowed(selector)
    }

    override func accessibilityTitleUIElement() -> Any? {
        reads += 1
        return nil
    }
}

private final class CellCaption: NSTextField {
    var deny = false

    override func isAccessibilitySelectorAllowed(_ selector: Selector) -> Bool {
        if deny, selector == #selector(NSAccessibilityProtocol.accessibilityValue) { return false }
        return super.isAccessibilitySelectorAllowed(selector)
    }

    override func accessibilityValue() -> String? { nil }
}

private final class Group: NSView {
    var exposed: [Any] = []
    override func accessibilityChildren() -> [Any]? { exposed }
}
