import AppKit
import AppKitTesting
import Testing

@MainActor
struct ControlValueTests {
    enum Kind: CaseIterable { case label, readOnly, field }
    enum Source: CaseIterable { case owner, empty, omitted, cell, both }

    @Test(arguments: Kind.allCases, Source.allCases)
    func aNativeFieldCanExposeDifferentTextFromItsCell(kind: Kind, source: Source) throws {
        let field: NSTextField
        if source == .cell {
            field =
                kind == .label ? NSTextField(labelWithString: "Original") : NSTextField(string: "Original")
        } else {
            let custom =
                kind == .label
                ? ReportedField(labelWithString: "Original") : ReportedField(string: "Original")
            custom.reported = source == .omitted ? nil : (source == .empty ? "" : "Translated")
            field = custom
        }
        if source == .cell || source == .both {
            let cell = ReportedCell(textCell: "Original")
            cell.isEditable = field.isEditable
            cell.isSelectable = field.isSelectable
            field.cell = cell
        }
        if kind == .readOnly {
            field.isEditable = false
            field.isSelectable = true
        }
        let root = NSView()
        field.frame = NSRect(x: 8, y: 8, width: 240, height: 26)
        root.addSubview(field)
        field.setAccessibilityIdentifier("status")
        let host = try AppKitHost(root)
        defer { host.close() }
        let expected: String? =
            switch source {
            case .owner, .both: "Translated"
            case .omitted: nil
            case .empty: ""
            case .cell: "Cell text"
            }
        let role: NSAccessibility.Role = kind == .field ? .textField : .staticText
        let element = try host.byRole(role, identifier: "status").exactlyOne()
        #expect(element.atLookup.value == expected)
        #expect(element.atLookup.name == (kind == .field || source == .empty ? nil : expected))
        #expect(try !host.debugTree().contains("Original"))
        #expect(field.stringValue == "Original")
        try host.checkIsolation()
    }

    @Test func aLiveOverrideSurvivesAnEditButCannotAuthorizeASelectionOfDifferentText() throws {
        let field = ReportedField(string: "Note")
        field.reported = "Saved"
        let host = try AppKitHost(field, size: NSSize(width: 240, height: 24))
        defer { host.close() }
        let target = host.byRole(.textField)
        let original = try target.exactlyOne()
        try original.focusForEditing()
        try host.pressKey(.rightArrow, modifiers: .command)
        try host.typePrintableASCII("x")
        let editor = try #require(field.currentEditor() as? NSTextView)
        let range = editor.selectedRange()
        #expect(editor.string == "Notex")
        #expect(try target.read().value == "Saved")
        expectFailure(.stale) { try original.selectAllText() }
        #expect(editor.selectedRange() == range)
        #expect(try original.hasFocusNow())
        field.reported = "Notex"
        #expect(original.atLookup.value == "Saved")
        #expect(try target.read().value == "Notex")
        try original.selectAllText()
        #expect(try original.textSelection().text == "Notex")
        try host.checkIsolation()
    }

    @Test func aCustomCheckboxReportsItsOwnTitleAndState() throws {
        let box = ReportedButton(checkboxWithTitle: "Original", target: nil, action: nil)
        box.reported = 0
        let host = try AppKitHost(box)
        defer { host.close() }
        let toggle = try host.byRole(.checkBox).exactlyOne()
        #expect(toggle.atLookup.name == "Translated")
        try toggle.press()
        #expect(box.state == .on)
        let current = try host.byRole(.checkBox).exactlyOne()
        #expect(current.atLookup.checkState == .off)
        #expect(try host.snapshot().first?.checkState == .off)
        box.reported = nil
        box.caption = nil
        let unnamed = try host.byRole(.checkBox).exactlyOne()
        #expect(
            unnamed.atLookup.value == nil && unnamed.atLookup.checkState == nil
                && unnamed.atLookup.name == nil)
        expectFailure(.stale) { try current.press() }
        #expect(box.state == .on)
        try host.checkIsolation()
    }

    @Test(arguments: [true, false])
    func aTitleOverridePreservesAnExplicitAccessibilityLabel(useCaption: Bool) throws {
        let box = ReportedButton(checkboxWithTitle: "Original", target: nil, action: nil)
        let label = useCaption ? "Original" : "Public"
        box.setAccessibilityLabel(label)
        let host = try AppKitHost(box)
        defer { host.close() }
        #expect(try host.byRole(.checkBox).read().name == label)
        box.caption = nil
        #expect(try host.byRole(.checkBox).read().name == label)
        try host.checkIsolation()
    }

    @Test(arguments: [true, false])
    func aLinkedLabelMustRespectBothValuePermissions(linkByCell: Bool) throws {
        let target = NSTextField(string: "")
        let caption = ReportedField(labelWithString: "Printed")
        let cell = ReportedCell(textCell: "Printed")
        caption.cell = cell
        caption.isEditable = false
        caption.isSelectable = false
        caption.reported = "Private"
        cell.denyValue = true
        if linkByCell {
            target.setAccessibilityTitleUIElement(cell)
        } else {
            target.setAccessibilityTitleUIElement(caption)
        }
        let host = try AppKitHost(NSStackView(views: [target, caption]))
        defer { host.close() }
        caption.reads = 0
        #expect(try host.byRole(.textField).read().name == nil)
        #expect(try !host.debugTree().contains("Private"))
        #expect(caption.reads == 0)
        try host.checkIsolation()
    }

    @Test func aTitleControlCannotSupplyItsCellsRestrictedValue() throws {
        let root = NSView()
        let name = NSTextField(string: "")
        let label = ReportedField(labelWithString: "Printed")
        let cell = ReportedCell(textCell: "Printed")
        label.cell = cell
        label.isEditable = false
        label.isSelectable = false
        label.reported = "Alternate"
        label.plainSubrole = true
        cell.protected = true
        root.addSubview(label)
        root.addSubview(name)
        name.setAccessibilityTitleUIElement(label)
        root.setAccessibilityChildren([try #require(name.cell)])
        let host = try AppKitHost(root)
        defer { host.close() }
        try #require(label.accessibilitySubrole() == nil)
        try #require(cell.accessibilitySubrole() == .secureTextField)
        label.reads = 0
        #expect(try host.byRole(.textField).read().name == nil)
        #expect(label.reads == 0)
        #expect(try !host.debugTree().contains("Alternate"))
        cell.protected = false
        #expect(try host.byRole(.textField).read().name == "Alternate")
        try host.checkIsolation()
    }

    @Test(arguments: [false, true])
    func losingValueAccessStopsBeforeTheFirstSelectionRead(_ owner: Bool) throws {
        let field = ReportedField(string: "Entry")
        let cell = ReportedCell(textCell: "Entry")
        cell.isEditable = true
        field.cell = cell
        field.reported = "Entry"
        let host = try AppKitHost(field)
        defer { host.close() }
        let entry = try host.byRole(.textField).exactlyOne()
        try #require(entry.atLookup.value == "Entry")
        field.denyValue = owner
        cell.denyValue = !owner
        field.reads = 0
        cell.ranges = 0
        expectFailure(.unsupported) { _ = try entry.textSelection() }
        #expect(cell.ranges == 0)
        #expect(field.reads == 0)
        #expect(field.currentEditor() == nil)
        #expect(try !entry.hasFocusNow())
        try host.checkIsolation()
    }

    @Test func aReplacedCellsSelectorsAreNotConsultedAfterReadingTheValue() throws {
        let field = ReportedField(string: "Entry")
        let cell = ReportedCell(textCell: "Entry")
        cell.isEditable = true
        field.cell = cell
        field.reported = "Entry"
        let host = try AppKitHost(field)
        defer { host.close() }
        field.onRead = {
            field.cell = NSTextFieldCell(textCell: "New")
            cell.controlView = field
            cell.recordAfterRemoval = true
        }
        expectFailure(.stale) { _ = try host.byRole(.textField).exactlyOne() }
        #expect(cell.recordAfterRemoval)
        #expect(cell.queriesAfterRemoval == 0)
        #expect(field.cell !== cell)
        try host.checkIsolation()
    }

    enum Revocation: CaseIterable { case owner, cell, secure }

    @Test(arguments: Revocation.allCases)
    func aValueCannotBePublishedIfTheGetterRevokesIt(_ change: Revocation) throws {
        let field = ReportedField(string: "Entry")
        let cell = ReportedCell(textCell: "Entry")
        cell.isEditable = true
        field.cell = cell
        field.reported = "Private"
        let host = try AppKitHost(field)
        defer { host.close() }
        field.reads = 0
        field.onRead = {
            switch change {
            case .owner: field.denyValue = true
            case .cell: cell.denyValue = true
            case .secure: field.protected = true
            }
        }
        expectFailure(.stale) { _ = try host.byRole(.textField).exactlyOne() }
        #expect(field.reads == 1)
        #expect(try host.byRole(.textField).read().value == nil)
        #expect(field.reads == 1)
        try host.checkIsolation()
    }

    @Test(arguments: [true, false])
    func aCaptionCannotBecomeEditableWhileSupplyingItsName(linked: Bool) throws {
        let root = NSView()
        let caption = ReportedField(labelWithString: "Before")
        caption.reported = "Private"
        let target = NSTextField(string: "")
        root.addSubview(caption)
        root.addSubview(target)
        if linked {
            target.setAccessibilityTitleUIElement(caption)
            root.setAccessibilityChildren([try #require(target.cell)])
        }
        let host = try AppKitHost(root)
        defer { host.close() }
        caption.onRead = { caption.isEditable = true }
        expectFailure(.stale) { _ = try host.debugTree() }
        #expect(try !host.debugTree().contains("Private"))
        try host.checkIsolation()
    }

    @Test func aSecureOwnerStopsSelectionAndCaretBeforeAnyEditorRequest() throws {
        let field = ReportedField(string: "Entry")
        let cell = ReportedCell(textCell: "Entry")
        cell.isEditable = true
        field.cell = cell
        field.protected = true
        field.reported = "Private"
        let host = try AppKitHost(field, size: NSSize(width: 240, height: 24))
        defer { host.close() }
        let element = try host.byRole(.textField).exactlyOne()
        cell.ranges = 0
        expectFailure(.unsupported) { _ = try element.textSelection() }
        #expect(cell.ranges == 0)
        expectFailure(.unsupported) { try element.selectAllText() }
        expectFailure(.unsupported) { try element.placeCaretAtCenter() }
        #expect(field.currentEditor() == nil)
        #expect(try !element.hasFocusNow())
        try host.checkIsolation()
    }

    enum Title: CaseIterable { case owner, cell, both, cellLabel, emptyLabel }
    @Test(arguments: Title.allCases)
    func aDefaultDrawingCaptionDoesNotDisplaceAnExplicitTitle(_ source: Title) throws {
        let button = NSButton(checkboxWithTitle: "Original", target: nil, action: nil)
        let cell = try #require(button.cell)
        if source == .cell || source == .both { cell.setAccessibilityTitle("Cell title") }
        if source != .cell { button.setAccessibilityTitle("Translated") }
        if source == .cellLabel { cell.setAccessibilityLabel("Cell label") }
        if source == .emptyLabel { button.setAccessibilityLabel("") }
        let host = try AppKitHost(button)
        defer { host.close() }
        let expected = source == .cellLabel ? "Cell label" : (source == .cell ? "Cell title" : "Translated")
        #expect(try host.byRole(.checkBox).read().name == expected)
        #expect(button.title == "Original")
        try host.checkIsolation()
    }

    @Test func aValueSetOnTheControlIsVisibleEvenWhenTheNativeStateDisagrees() throws {
        let box = NSButton(checkboxWithTitle: "Switch", target: nil, action: nil)
        let button = NSButton(title: "Button", target: nil, action: nil)
        let slider = NSSlider(value: 2, minValue: 0, maxValue: 10, target: nil, action: nil)
        box.setAccessibilityValue(NSNumber(value: 1))
        button.setAccessibilityValue(NSNumber(value: 1))
        slider.setAccessibilityValue(NSNumber(value: 7))
        let host = try AppKitHost(NSStackView(views: [box, button, slider]))
        defer { host.close() }
        #expect(try host.byRole(.checkBox).read().checkState == .on)
        #expect(try host.byRole(.button).read().value == "1")
        #expect(try host.byRole(.slider).read().value == "7")
        #expect(box.state == .off)
        #expect(slider.doubleValue == 2)
        try host.checkIsolation()
    }

    @Test func theOwnerCanSupplyTheSecureSubroleWhileItsCellExposesPlainText() throws {
        let field = ReportedField(string: "Entry")
        field.protected = true
        let host = try AppKitHost(field)
        defer { host.close() }
        #expect(try host.byRole(.textField).read().subrole == .secureTextField)
        #expect(try host.byRole(.textField).read().value == nil)
        #expect(try !host.debugTree().contains("Entry"))
        try host.checkIsolation()
    }

    @Test(arguments: [false, true])
    func aSecureSnapshotCannotRevealTextWhenTheNameGetterClearsProtection(staticLabel: Bool) throws {
        let field = staticLabel ? ReportedField(labelWithString: "Printed") : ReportedField(string: "Entry")
        field.reported = "Private"
        field.protected = true
        let host = try AppKitHost(field)
        defer { host.close() }
        field.reads = 0
        field.onLabel = { field.protected = false }
        let candidate = try host.byRole(staticLabel ? .staticText : .textField).exactlyOne()
        #expect(!field.protected)
        #expect(candidate.atLookup.subrole == .secureTextField)
        #expect(candidate.atLookup.value == nil)
        #expect(candidate.atLookup.name == nil)
        #expect(field.reads == 0)
        #expect(try host.byRole(staticLabel ? .staticText : .textField).read().value == "Private")
        try host.checkIsolation()
    }

    @Test(arguments: [false, true])
    func theStandardSecureSubroleCanBeOnEitherSideOfATextField(owner: Bool) throws {
        let field = NSTextField(string: "Entry")
        let cell = try #require(field.cell)
        if owner {
            field.setAccessibilitySubrole(.secureTextField)
        } else {
            cell.setAccessibilitySubrole(.secureTextField)
        }
        let host = try AppKitHost(field)
        defer { host.close() }
        let candidate = try host.byRole(.textField).exactlyOne()
        #expect(candidate.atLookup.subrole == .secureTextField)
        #expect(candidate.atLookup.value == nil)
        expectFailure(.unsupported) { _ = try candidate.textSelection() }
        #expect(try !host.debugTree().contains("Entry"))
        try host.checkIsolation()
    }

    @Test(arguments: [false, true])
    func aLinkedCaptionCannotLoseItsSecureFlagAndSupplyTheName(linkByCell: Bool) throws {
        let root = NSView()
        let caption = ReportedField(labelWithString: "Printed")
        let field = NSTextField(string: "Entry")
        let cell = try #require(caption.cell)
        if linkByCell {
            field.setAccessibilityTitleUIElement(cell)
        } else {
            field.setAccessibilityTitleUIElement(caption)
        }
        root.addSubview(caption)
        root.addSubview(field)
        root.setAccessibilityChildren([try #require(field.cell)])
        caption.protected = true
        caption.reported = "Private"
        let host = try AppKitHost(root)
        defer { host.close() }
        caption.reads = 0
        caption.onLabel = { caption.protected = false }
        #expect(try host.byRole(.textField).read().name == nil)
        #expect(!caption.protected)
        #expect(caption.reads == 0)
        #expect(try host.byRole(.textField).read().name == "Private")
        try host.checkIsolation()
    }

    enum Guard: CaseIterable { case owner, cell, secureOwner }

    @Test(arguments: Guard.allCases)
    func aCustomValueCannotBypassDeniedOrSecureAccess(_ kind: Guard) throws {
        let field = ReportedField(string: "Entry")
        let cell = ReportedCell(textCell: "Entry")
        cell.isEditable = true
        field.cell = cell
        field.reported = "Alternate"
        field.denyValue = kind == .owner
        field.protected = kind == .secureOwner
        cell.denyValue = kind == .cell
        let host = try AppKitHost(field)
        defer { host.close() }
        field.reads = 0
        let entry = try host.byRole(.textField).exactlyOne()
        #expect(entry.atLookup.value == nil)
        #expect(field.reads == 0)
        #expect(try !host.debugTree().contains("Alternate"))
        try host.checkIsolation()
    }

    @Test(arguments: [false, true])
    func aValueReadMustFinishOnTheOriginalFieldAndCell(replace: Bool) throws {
        let root = NSView()
        let field = ReportedField(string: "Entry")
        let container = NSView()
        root.addSubview(field)
        root.addSubview(container)
        let original = try #require(field.cell)
        let host = try AppKitHost(root)
        defer { host.close() }
        field.reported = "Changed"
        field.reads = 0
        field.onRead = {
            if replace {
                field.cell = NSTextFieldCell(textCell: "New")
                original.controlView = field
            } else {
                container.addSubview(field)
            }
        }
        expectFailure(.stale) { _ = try host.byRole(.textField).exactlyOne() }
        #expect(field.reads == 1)
        try host.checkIsolation()
    }

    @Test func searchComboAndSliderOverridesAreNotLostToTheCell() throws {
        let search = ReportedSearch()
        search.stringValue = "Query"
        let combo = ReportedCombo()
        combo.stringValue = "Alpha"
        let slider = ReportedSlider(value: 2, minValue: 0, maxValue: 10, target: nil, action: nil)
        let host = try AppKitHost(NSStackView(views: [search, combo, slider]))
        defer { host.close() }
        #expect(try host.byRole(.textField, subrole: .searchField).read().value == "Visible search")
        #expect(try host.byRole(.comboBox).read().value == "Visible choice")
        #expect(try host.byRole(.slider).read().value == "7")
        #expect(slider.doubleValue == 2)
        try host.checkIsolation()
    }
}

private final class ReportedField: NSTextField {
    var reported: String?
    var denyValue = false
    var protected = false
    var plainSubrole = false
    var reads = 0
    var onRead: (() -> Void)?
    var onLabel: (() -> Void)?

    override func accessibilityLabel() -> String? {
        let handler = onLabel
        onLabel = nil
        handler?()
        return super.accessibilityLabel()
    }

    override func accessibilitySubrole() -> NSAccessibility.Subrole? {
        if plainSubrole { return nil }
        return protected ? .secureTextField : super.accessibilitySubrole()
    }

    override func isAccessibilitySelectorAllowed(_ selector: Selector) -> Bool {
        if denyValue && selector == #selector(NSAccessibilityProtocol.accessibilityValue) { return false }
        return super.isAccessibilitySelectorAllowed(selector)
    }

    override func accessibilityValue() -> String? {
        reads += 1
        let action = onRead
        onRead = nil
        action?()
        return reported
    }
}

private final class ReportedCell: NSTextFieldCell {
    var protected = false
    var recordAfterRemoval = false
    var queriesAfterRemoval = 0
    var ranges = 0
    override func accessibilitySubrole() -> NSAccessibility.Subrole? {
        protected ? .secureTextField : super.accessibilitySubrole()
    }
    override func accessibilitySelectedTextRange() -> NSRange {
        ranges += 1
        return super.accessibilitySelectedTextRange()
    }
    var denyValue = false
    override func isAccessibilitySelectorAllowed(_ selector: Selector) -> Bool {
        if recordAfterRemoval { queriesAfterRemoval += 1 }
        if denyValue && selector == #selector(NSAccessibilityProtocol.accessibilityValue) { return false }
        return super.isAccessibilitySelectorAllowed(selector)
    }

    override func accessibilityValue() -> Any? { "Cell text" }
}

private final class ReportedButton: NSButton {
    var caption: String? = "Translated"
    var reported: NSNumber?
    override func accessibilityTitle() -> String? { caption }
    override func accessibilityValue() -> Any? { reported }
}

private final class ReportedSlider: NSSlider {
    override func accessibilityValue() -> Any? { NSNumber(value: 7) }
}

private final class ReportedSearch: NSSearchField {
    override func accessibilityValue() -> String? { "Visible search" }
}

private final class ReportedCombo: NSComboBox {
    override func accessibilityValue() -> String? { "Visible choice" }
}
