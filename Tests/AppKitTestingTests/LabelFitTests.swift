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
        root.onThirdRead = { label.frame.size.width = 48 }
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
        root.onThirdRead = { label.denyValue = true }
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
    var onThirdRead: (() -> Void)?

    override func accessibilityChildren() -> [Any]? {
        reads += 1
        if reads == 3 { onThirdRead?() }
        return subviews
    }
}

private final class GuardedLabel: NSTextField {
    var denyValue = false
    var reads = 0
    var onConfirmation: (() -> Void)?

    override func isAccessibilitySelectorAllowed(_ selector: Selector) -> Bool {
        if denyValue, selector == #selector(NSAccessibilityProtocol.accessibilityValue) { return false }
        return super.isAccessibilitySelectorAllowed(selector)
    }

    override func currentEditor() -> NSText? {
        reads += 1
        if reads == 2 { onConfirmation?() }
        return super.currentEditor()
    }
}

extension LabelFitTests {
    @Test func aScopeCallbackCanMoveTheLabelWithoutChangingItsBounds() throws {
        let label = NSTextField(labelWithString: title)
        let root = ChangingGroup()
        root.setAccessibilityElement(true)
        root.setAccessibilityRole(.group)
        label.sizeToFit()
        root.addSubview(label)
        let host = try AppKitHost(root)
        defer { host.close() }
        let caption = try host.staticText(title)
        root.reads = 0
        root.onThirdRead = { label.frame.origin.x = -40 }
        expectFailure(.stale) { _ = try caption.textLayout }
        #expect(try caption.textLayout.isClippedByAncestors)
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
