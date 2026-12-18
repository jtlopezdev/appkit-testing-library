import AppKit
import AppKitTesting
import Testing

@MainActor
struct LabelFitTests {
    private let title = "Search results for the selected document"

    @Test func aFullyVisibleLabelCanStillLoseText() throws {
        let label = NSTextField(labelWithString: title)
        let root = NSView()
        root.addSubview(label)
        let host = try AppKitHost(root, size: NSSize(width: 600, height: 120))
        defer { host.close() }
        let caption = try host.byRole(.staticText, name: title).exactlyOne()
        for mode in [NSLineBreakMode.byClipping, .byTruncatingHead, .byTruncatingMiddle, .byTruncatingTail] {
            label.lineBreakMode = mode
            label.frame = NSRect(x: 10, y: 10, width: 48, height: 30)
            let geometry = try caption.geometry
            #expect(geometry.visibleRect == geometry.frame)
            #expect(try !caption.textFits)
            label.sizeToFit()
            #expect(try caption.textFits)
            label.frame.size.height = 4
            #expect(try !caption.textFits)
        }
        try host.checkIsolation()
    }

    @Test func wrappingMustFitBothHeightAndLineLimit() throws {
        let label = NSTextField(wrappingLabelWithString: title)
        let root = NSView()
        root.addSubview(label)
        let host = try AppKitHost(root, size: NSSize(width: 600, height: 300))
        defer { host.close() }
        let caption = try host.byRole(.staticText, name: title).exactlyOne()
        label.frame = NSRect(x: 10, y: 10, width: 75, height: 24)
        #expect(try !caption.textFits)
        label.frame.size.height = 250
        #expect(try caption.textFits)
        label.cell?.truncatesLastVisibleLine = true
        for limit in [1, 2] {
            label.maximumNumberOfLines = limit
            #expect(try !caption.textFits)
            #expect(label.maximumNumberOfLines == limit)
        }
        label.frame.size.width = 540
        #expect(try caption.textFits)
        try host.checkIsolation()
    }

    @Test func paragraphTruncationOverridesTheWrappingField() throws {
        let label = NSTextField(wrappingLabelWithString: title)
        let root = NSView()
        root.addSubview(label)
        let host = try AppKitHost(root, size: NSSize(width: 600, height: 300))
        defer { host.close() }
        for mode in [NSLineBreakMode.byClipping, .byTruncatingHead, .byTruncatingMiddle, .byTruncatingTail] {
            let paragraph = NSMutableParagraphStyle()
            paragraph.lineBreakMode = mode
            label.attributedStringValue = NSAttributedString(
                string: title, attributes: [.paragraphStyle: paragraph, .font: NSFont.systemFont(ofSize: 13)])
            label.frame = NSRect(x: 10, y: 10, width: 75, height: 250)
            let caption = try host.byRole(.staticText, name: title).exactlyOne()
            #expect(try !caption.textFits)
            label.frame.size.width = 540
            #expect(try caption.textFits)
        }
        try host.checkIsolation()
    }

    @Test func theFinalTreeReadCanInvalidateTheMeasurement() throws {
        let label = NSTextField(labelWithString: title)
        let root = ChangingGroup()
        root.setAccessibilityElement(true)
        root.setAccessibilityRole(.group)
        label.frame = NSRect(x: 10, y: 10, width: 540, height: 30)
        root.addSubview(label)
        let host = try AppKitHost(root, size: NSSize(width: 600, height: 120))
        defer { host.close() }
        let caption = try host.byRole(.staticText, name: title).exactlyOne()
        root.reads = 0
        root.onRead = { label.frame.size.width = 48 }
        expectFailure(.stale) { _ = try caption.textFits }
        #expect(label.bounds.width == 48)
        #expect(try !caption.textFits)
    }

    @Test func aStableAccessibleNameCannotBypassRevokedValueAccess() throws {
        let label = GuardedLabel(labelWithString: title)
        label.setAccessibilityLabel("Summary")
        let root = ChangingGroup()
        root.setAccessibilityElement(true)
        root.setAccessibilityRole(.group)
        label.sizeToFit()
        root.addSubview(label)
        let host = try AppKitHost(root)
        defer { host.close() }
        let caption = try host.byRole(.staticText, name: "Summary").exactlyOne()
        root.reads = 0
        root.onRead = { label.denyValue = true }
        expectFailure(.unsupported) { _ = try caption.textFits }
        #expect(label.denyValue)
        try host.checkIsolation()
    }

    @Test func ancestorClippingIsSeparateAndAReplacedLabelIsStale() throws {
        let label = NSTextField(labelWithString: title)
        let root = NSView()
        root.addSubview(label)
        label.frame = NSRect(x: 0, y: 0, width: 560, height: 36)
        let host = try AppKitHost(root, size: NSSize(width: 120, height: 60))
        defer { host.close() }
        let caption = try host.byRole(.staticText, name: title).exactlyOne()
        let geometry = try caption.geometry
        #expect(geometry.visibleRect.width < geometry.frame.width)
        #expect(try caption.textFits)
        label.removeFromSuperview()
        root.addSubview(NSTextField(labelWithString: title))
        expectFailure(.stale) { _ = try caption.textFits }
    }

    @Test func unsupportedControlsCannotPassAsFittingLabels() throws {
        let field = NSTextField(string: "private")
        field.setAccessibilityLabel("Query")
        let host = try AppKitHost(field)
        defer { host.close() }
        let input = try host.byRole(.textField, name: "Query").exactlyOne()
        expectFailure(.unsupported) { _ = try input.textFits }
    }

    @Test func aFontChangeCanOverflowTheSameFrame() throws {
        let label = NSTextField(labelWithString: "Notes")
        label.font = .systemFont(ofSize: 12)
        let host = try AppKitHost(label, size: NSSize(width: 90, height: 90))
        defer { host.close() }
        let caption = try host.byRole(.staticText, name: "Notes").exactlyOne()
        #expect(try caption.textFits)
        label.attributedStringValue = NSAttributedString(
            string: "Notes", attributes: [.font: NSFont.systemFont(ofSize: 54)])
        #expect(try !caption.textFits)
        #expect(label.bounds.width == 90)
    }

    @Test func aSingleGlyphCannotWrapIntoAnArbitrarilyNarrowColumn() throws {
        let label = NSTextField(wrappingLabelWithString: "W")
        label.font = .systemFont(ofSize: 42)
        let host = try AppKitHost(label, size: NSSize(width: 12, height: 140))
        defer { host.close() }
        let caption = try host.byRole(.staticText, name: "W").exactlyOne()
        #expect(try !caption.textFits)
    }

    @Test func aHardBreakStillCountsAgainstTheLineLimit() throws {
        let label = NSTextField(labelWithString: "one\ntwo")
        label.maximumNumberOfLines = 1
        let host = try AppKitHost(label, size: NSSize(width: 250, height: 100))
        defer { host.close() }
        let caption = try host.byRole(.staticText).exactlyOne()
        #expect(try !caption.textFits)
        label.maximumNumberOfLines = 2
        #expect(try caption.textFits)
    }

    @Test func anUnreadableLabelDoesNotExposeFit() throws {
        let label = GuardedLabel(labelWithString: title)
        let host = try AppKitHost(label)
        defer { host.close() }
        let caption = try host.byRole(.staticText).exactlyOne()
        label.denyValue = true
        expectFailure(.stale) { _ = try caption.textFits }
        let restricted = try host.byRole(.staticText).exactlyOne()
        expectFailure(.unsupported) { _ = try restricted.textFits }
    }

    @Test func aLabelRemovedDuringConfirmationCannotPass() throws {
        let label = GuardedLabel(labelWithString: title)
        let root = NSView()
        label.sizeToFit()
        root.addSubview(label)
        let host = try AppKitHost(root)
        defer { host.close() }
        let caption = try host.byRole(.staticText).exactlyOne()
        label.reads = 0
        label.onConfirmation = { [weak label] in label?.removeFromSuperview() }
        expectFailure(.stale) { _ = try caption.textFits }
        #expect(label.superview == nil)
    }
}

private final class ChangingGroup: NSView {
    var reads = 0
    var trigger = 3
    var onRead: (() -> Void)?

    override func accessibilityChildren() -> [Any]? {
        reads += 1
        if reads == trigger { onRead?() }
        return subviews
    }
}

final class GuardedLabel: NSTextField {
    var denyValue = false
    var valueChecks = 0
    var onLastValueCheck: (() -> Void)?
    var reads = 0
    var trigger = 2
    var onConfirmation: (() -> Void)?

    override func isAccessibilitySelectorAllowed(_ selector: Selector) -> Bool {
        if selector == #selector(NSAccessibilityProtocol.accessibilityValue) {
            valueChecks += 1
            if valueChecks == trigger { onLastValueCheck?() }
            if denyValue { return false }
        }
        return super.isAccessibilitySelectorAllowed(selector)
    }

    override func currentEditor() -> NSText? {
        reads += 1
        if reads == trigger { onConfirmation?() }
        return super.currentEditor()
    }
}

extension LabelFitTests {
    @Test(arguments: [2, 3, 4])
    func aScopeCallbackCanMoveTheLabelWithoutChangingItsBounds(read: Int) throws {
        let label = NSTextField(labelWithString: title)
        let root = ChangingGroup()
        root.setAccessibilityElement(true)
        root.setAccessibilityRole(.group)
        label.sizeToFit()
        root.addSubview(label)
        let host = try AppKitHost(root)
        defer { host.close() }
        let caption = try host.staticText(title)
        try #require(try !caption.textLayout.isClippedByAncestors)
        root.reads = 0
        root.trigger = read
        root.onRead = { label.frame.origin.x = -40 }
        expectFailure(.stale) { _ = try caption.textLayout }
        #expect(label.frame.minX == -40)
        #expect(try caption.textLayout.isClippedByAncestors)
    }

    @Test func aStaticRoleCannotAuthorizeMeasuringAnEditableField() throws {
        let root = NSView()
        let field = NSTextField(frame: NSRect(x: 4, y: 0, width: 260, height: 40))
        field.stringValue = "Ready"
        field.setAccessibilityLabel("Status")
        field.setAccessibilityRole(.staticText)
        field.cell?.setAccessibilityRole(.staticText)
        root.addSubview(field)
        let host = try AppKitHost(root)
        defer { host.close() }
        try #require(field.isEditable)
        let idle = try host.staticText("Status")
        expectFailure(.unsupported) { _ = try idle.textLayout }
        let window = try #require(field.window)
        try #require(window.makeFirstResponder(field))
        let editor = try #require(field.currentEditor())
        let active = try host.staticText("Status")
        expectFailure(.unsupported) { _ = try active.textLayout }
        #expect(window.firstResponder === editor)
        #expect(editor.string == "Ready")
    }

    @Test func aFinalScopeReadCanGiveFocusToAnotherControl() throws {
        let root = ChangingGroup()
        root.setAccessibilityElement(true)
        root.setAccessibilityRole(.group)
        let label = NSTextField(labelWithString: "Ready")
        label.frame = NSRect(x: 0, y: 0, width: 160, height: 30)
        let peer = NSTextField(frame: NSRect(x: 0, y: 30, width: 260, height: 40))
        root.addSubview(label)
        root.addSubview(peer)
        let host = try AppKitHost(root)
        defer { host.close() }
        let status = try host.staticText("Ready")
        root.reads = 0
        try #require(try status.textLayout.fitsWithoutClipping)
        root.trigger = root.reads
        root.reads = 0
        root.onRead = { _ = peer.window?.makeFirstResponder(peer) }
        expectFailure(.stale) { _ = try status.textLayout }
        let editor = try #require(peer.currentEditor())
        #expect(peer.window?.firstResponder === editor)
        #expect(try status.textLayout.fitsWithoutClipping)
    }
}

private final class MovingLabel: NSTextField {
    var measurements = 0
    var onFinalMeasurement: (() -> Void)?

    override var intrinsicContentSize: NSSize {
        let size = super.intrinsicContentSize
        measurements += 1
        if measurements == 3 { onFinalMeasurement?() }
        return size
    }
}

extension LabelFitTests {
    @Test func theFinalIntrinsicReadCannotDetachTheLabel() throws {
        let label = MovingLabel(labelWithString: title)
        let root = NSView()
        root.addSubview(label)
        label.sizeToFit()
        let host = try AppKitHost(root)
        defer { host.close() }
        let caption = try host.staticText(title)
        label.measurements = 0
        label.onFinalMeasurement = { [weak label] in label?.removeFromSuperview() }
        expectFailure(.stale) { _ = try caption.textLayout }
        #expect(label.superview == nil)
    }
}

extension LabelFitTests {
    enum SizingChange: CaseIterable {
        case border, bezel, preferredWidth, fitOnly
    }

    @Test(arguments: SizingChange.allCases)
    func aFinalScopeReadCanChangeCellInsetsOrIntrinsicSize(_ change: SizingChange) throws {
        let label = NSTextField(wrappingLabelWithString: title)
        label.setAccessibilityLabel("Summary")
        let root = ChangingGroup()
        root.setAccessibilityElement(true)
        root.setAccessibilityRole(.group)
        root.addSubview(label)
        let host = try AppKitHost(root, size: NSSize(width: 600, height: 180))
        defer { host.close() }
        let caption = try host.staticText("Summary")
        label.frame = NSRect(x: 0, y: 0, width: 540, height: 100)
        label.frame.size.height = try caption.textLayout.requiredHeight
        let before = try caption.textLayout
        try #require(before.fitsWithoutClipping)
        root.reads = 0
        if change == .fitOnly {
            try #require(try caption.textFits)
        } else {
            try #require(try caption.textLayout == before)
        }
        root.trigger = root.reads
        root.reads = 0
        root.onRead = {
            switch change {
            case .border, .fitOnly: label.isBordered = true
            case .bezel: label.isBezeled = true
            case .preferredWidth: label.preferredMaxLayoutWidth = 64
            }
        }
        expectFailure(.stale) {
            if change == .fitOnly { _ = try caption.textFits } else { _ = try caption.textLayout }
        }
        let after = try caption.textLayout
        #expect(before.frame == after.frame)
        if change == .preferredWidth {
            #expect(after.intrinsicWidth < before.intrinsicWidth)
        } else {
            #expect(!after.fits)
            #expect(try !caption.textFits)
        }
    }

    @Test(arguments: [true, false])
    func editorInspectionCanRenameTheLabelOrRevokeAccess(_ rename: Bool) throws {
        let label = GuardedLabel(labelWithString: title)
        label.setAccessibilityLabel("Summary")
        let host = try AppKitHost(label)
        defer { host.close() }
        let caption = try host.staticText("Summary")
        _ = try caption.textLayout
        label.reads = 0
        try #require(try caption.textLayout.fits)
        label.trigger = label.reads
        label.reads = 0
        label.onConfirmation = { [weak label] in
            if rename { label?.setAccessibilityLabel("Changed") } else { label?.denyValue = true }
        }
        expectFailure(rename ? .stale : .unsupported) { _ = try caption.textLayout }
        if rename {
            #expect(try host.staticText("Changed").textLayout.fits)
        } else {
            #expect(label.denyValue)
        }
    }

    @Test func aPermissionCallbackCanRenameTheLabel() throws {
        let label = GuardedLabel(labelWithString: title)
        label.setAccessibilityLabel("Summary")
        let host = try AppKitHost(label)
        defer { host.close() }
        let caption = try host.staticText("Summary")
        _ = try caption.textLayout
        label.valueChecks = 0
        try #require(try caption.textLayout.fits)
        label.trigger = label.valueChecks
        label.valueChecks = 0
        label.onLastValueCheck = { [weak label] in label?.setAccessibilityLabel("Changed") }
        expectFailure(.stale) { _ = try caption.textLayout }
        #expect(try host.staticText("Changed").textLayout.fits)
    }
}
