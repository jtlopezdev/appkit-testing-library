import AppKit
import AppKitTesting
import Testing

private final class ChangingClip: NSTextField {
    var reads = 0
    var trigger = 2
    var onRead: (() -> Void)?

    override var visibleRect: NSRect {
        let rect = super.visibleRect
        reads += 1
        if reads == trigger { onRead?() }
        return rect
    }
}

private final class RestrictedArea: NSTextView {
    override func isAccessibilitySelectorAllowed(_ selector: Selector) -> Bool {
        if selector == #selector(NSAccessibilityProtocol.accessibilityValue) { return false }
        return super.isAccessibilitySelectorAllowed(selector)
    }
}

private final class ChangingLayoutManager: NSLayoutManager {
    var reads = 0
    var maskSecondRange = false
    var onSecondRead: (@MainActor () -> Void)?

    override func truncatedGlyphRange(inLineFragmentForGlyphAt glyphIndex: Int) -> NSRange {
        let range = super.truncatedGlyphRange(inLineFragmentForGlyphAt: glyphIndex)
        reads += 1
        if reads == 2 && maskSecondRange { return NSRange(location: NSNotFound, length: 0) }
        if reads == 2, let onSecondRead { MainActor.assumeIsolated { onSecondRead() } }
        return range
    }
}

@MainActor
struct CallbackTests {
    @Test(arguments: [true, false], [1, 2])
    func readingTheNeighborCanInvalidateTheFirstElement(remove: Bool, read: Int) throws {
        let label = NSTextField(labelWithString: "Status")
        let neighbor = ChangingClip(labelWithString: "Folder")
        let root = NSView()
        for child in [label, neighbor] {
            child.sizeToFit()
            root.addSubview(child)
        }
        let host = try AppKitHost(root)
        defer { host.close() }
        let status = try host.staticText("Status")
        let folder = try host.staticText("Folder")
        neighbor.reads = 0
        neighbor.trigger = read
        neighbor.onRead = {
            if remove { label.removeFromSuperview() } else { label.frame.origin.x = 300 }
        }
        expectFailure(.stale) { _ = try status.overlaps(folder) }
        if remove {
            #expect(label.superview == nil)
        } else {
            #expect(try !status.overlaps(folder))
        }
    }

    @Test func restrictedValuesCannotBeInspectedThroughGlyphLayout() throws {
        let text = RestrictedArea(usingTextLayoutManager: false)
        text.string = "secret"
        let host = try AppKitHost(text)
        defer { host.close() }
        let area = try host.byRole(.textArea).exactlyOne()
        #expect(area.atLookup.value == nil)
        expectFailure(.unsupported) { _ = try area.hasTruncatedGlyphs }
    }

    @Test func glyphInspectionRechecksTheViewAfterTheLayoutManagerRuns() throws {
        let text = NSTextView(usingTextLayoutManager: false)
        text.string = "One line"
        let manager = ChangingLayoutManager()
        try #require(text.textContainer).replaceLayoutManager(manager)
        let root = NSView()
        text.frame = NSRect(x: 0, y: 0, width: 280, height: 80)
        root.addSubview(text)
        let host = try AppKitHost(root)
        defer { host.close() }
        let area = try host.byRole(.textArea).exactlyOne()
        manager.reads = 0
        manager.onSecondRead = { [weak text] in text?.removeFromSuperview() }
        expectFailure(.stale) { _ = try area.hasTruncatedGlyphs }
        #expect(text.superview == nil)
    }

    @Test func inconsistentGlyphRangesInvalidateAnOtherwiseStableLayout() throws {
        let text = NSTextView(usingTextLayoutManager: false)
        text.isHorizontallyResizable = false
        text.isVerticallyResizable = false
        text.string = String(repeating: "Truncate ", count: 12)
        text.font = .systemFont(ofSize: 13)
        let container = try #require(text.textContainer)
        container.maximumNumberOfLines = 1
        container.lineBreakMode = .byTruncatingTail
        let manager = ChangingLayoutManager()
        container.replaceLayoutManager(manager)
        let host = try AppKitHost(text, size: NSSize(width: 88, height: 80))
        defer { host.close() }
        let area = try host.byRole(.textArea).exactlyOne()
        try #require(try area.hasTruncatedGlyphs == true)
        // Suppress just one native answer. Text, size and owner stay the same.
        manager.reads = 0
        manager.maskSecondRange = true
        expectFailure(.stale) { _ = try area.hasTruncatedGlyphs }
        #expect(try area.hasTruncatedGlyphs == true)
    }

    @Test func neitherReflectionNorNewWindowsExposePreviousRequests() throws {
        let recorder = AnnouncementRecorder()
        weak var original: NSWindow?
        try autoreleasepool {
            let view = NSView()
            let host = try AppKitHost(view)
            defer { host.close() }
            original = view.window
            recorder.record(try #require(original), "private feedback")
            #expect(Mirror(reflecting: recorder).children.isEmpty)
        }
        #expect(original == nil)
        #expect(recorder.requestCount == 1)
        let next = try AppKitHost(NSView())
        defer { next.close() }
        #expect(try recorder.messages(in: next).isEmpty)
        #expect(try recorder.requests(in: next).isEmpty)
    }
}

extension CallbackTests {
    @Test func aNeighborCanChangeClippingWithoutMovingEitherControl() throws {
        let label = NSTextField(labelWithString: "Status")
        let neighbor = ChangingClip(labelWithString: "Folder")
        let root = NSView()
        let wrapper = NSView(frame: NSRect(x: 0, y: 0, width: 200, height: 48))
        wrapper.clipsToBounds = true
        wrapper.autoresizesSubviews = false
        root.addSubview(wrapper)
        wrapper.addSubview(label)
        root.addSubview(neighbor)
        label.frame = NSRect(x: 20, y: 4, width: 80, height: 32)
        neighbor.frame = label.frame
        let host = try AppKitHost(root)
        defer { host.close() }
        let status = try host.staticText("Status")
        let folder = try host.staticText("Folder")
        #expect(try status.overlaps(folder))
        neighbor.reads = 0
        neighbor.onRead = { wrapper.frame.size.width = 10 }
        expectFailure(.stale) { _ = try status.overlaps(folder) }
        #expect(label.frame == neighbor.frame)
        #expect(try !status.overlaps(folder))
    }

    @Test func theFinalClipReadCanHideAnOtherwiseFittingLabel() throws {
        let label = ChangingClip(labelWithString: "Status")
        label.sizeToFit()
        let root = NSView()
        root.addSubview(label)
        let host = try AppKitHost(root)
        defer { host.close() }
        let status = try host.staticText("Status")
        label.reads = 0
        #expect(try status.textLayout.fitsWithoutClipping)
        label.trigger = label.reads
        label.reads = 0
        label.onRead = { [weak label] in label?.isHidden = true }
        expectFailure(.stale) { _ = try status.textLayout }
        #expect(label.isHidden)
    }

    @Test func aClippedFrameExplainsAResizeFailureWithoutDisclosingItsLabel() throws {
        let root = NSView()
        let label = NSTextField(labelWithString: "secret")
        label.frame = NSRect(x: 0, y: 0, width: 200, height: 30)
        root.addSubview(label)
        let host = try AppKitHost(root)
        defer { host.close() }
        try host.resize(to: NSSize(width: 120, height: 60))
        let layout = try host.staticText("secret").textLayout
        let report = try host.failureReport()
        #expect(report.contains("resize"))
        #expect(report.contains("frame=\(layout.frame)"))
        #expect(report.contains("visible=\(layout.visibleRect)"))
        #expect(!report.contains("secret"))
    }
}

private final class GlyphGroup: NSView {
    var reads = 0
    var trigger = 0
    var onRead: (() -> Void)?

    override func accessibilityChildren() -> [Any]? {
        reads += 1
        if reads == trigger { onRead?() }
        return subviews
    }
}

extension CallbackTests {
    enum GlyphChange: CaseIterable {
        case text, font, width, limit, exclusion
    }

    @Test(arguments: GlyphChange.allCases)
    func finalTreeReadCanInvalidateGlyphLayout(change: GlyphChange) throws {
        let text = NSTextView(usingTextLayoutManager: false)
        text.isVerticallyResizable = false
        text.isHorizontallyResizable = false
        let long = "The quick brown fox jumps over the lazy dog"
        text.string = change == .width || change == .limit ? long : "Ready"
        text.font = .systemFont(ofSize: 12)
        let root = GlyphGroup()
        root.setAccessibilityElement(true)
        root.setAccessibilityRole(.group)
        root.addSubview(text)
        text.frame = NSRect(x: 0, y: 0, width: change == .width ? 640 : 90, height: 128)
        let host = try AppKitHost(root)
        defer { host.close() }
        let container = try #require(text.textContainer)
        container.maximumNumberOfLines = change == .limit ? 0 : 1
        container.lineBreakMode = .byTruncatingTail
        let exclusion = NSBezierPath(rect: NSRect(x: 0, y: 0, width: 2, height: 120))
        if change == .exclusion { container.exclusionPaths = [exclusion] }
        let area = try host.byRole(.textArea).exactlyOne()
        root.reads = 0
        try #require(try area.hasTruncatedGlyphs == false)
        root.trigger = root.reads
        root.reads = 0
        root.onRead = {
            switch change {
            case .text: text.string = long
            case .font: text.font = .systemFont(ofSize: 40)
            case .width: text.frame.size.width = 90
            case .limit: container.maximumNumberOfLines = 1
            case .exclusion:
                // A layout callback can reuse the same mutable path while
                // changing the space available for the first line.
                container.exclusionPaths = []
                exclusion.removeAllPoints()
                exclusion.appendRect(NSRect(x: 0, y: 0, width: 60, height: 120))
                container.exclusionPaths = [exclusion]
            }
        }
        expectFailure(.stale) { _ = try area.hasTruncatedGlyphs }
        #expect(try area.hasTruncatedGlyphs == true)
    }
}

private final class PermissionArea: NSTextView {
    var denyValue = false
    var valueChecks = 0
    var trigger = 0
    var change: (() -> Void)?

    override func isAccessibilitySelectorAllowed(_ selector: Selector) -> Bool {
        if selector == #selector(NSAccessibilityProtocol.accessibilityValue) {
            valueChecks += 1
            if valueChecks == trigger { change?() }
            if denyValue { return false }
        }
        return super.isAccessibilitySelectorAllowed(selector)
    }
}

extension CallbackTests {
    enum LaterChange: CaseIterable { case revokeAccess, rename, ignore, enabled }

    @Test(arguments: [true, false], LaterChange.allCases)
    func aLaterSiblingCanInvalidateTextMeasurement(label: Bool, change: LaterChange) throws {
        let field = GuardedLabel(labelWithString: "Ready")
        let text = PermissionArea(usingTextLayoutManager: false)
        text.string = "Ready"
        let subject: NSView = label ? field : text
        subject.frame = NSRect(x: 0, y: 0, width: 220, height: 40)
        subject.setAccessibilityLabel("Status")
        let root = GlyphGroup()
        let sibling = GlyphGroup()
        for group in [root, sibling] {
            group.setAccessibilityRole(.group)
            group.setAccessibilityElement(true)
        }
        root.addSubview(subject)
        root.addSubview(sibling)
        let host = try AppKitHost(root)
        defer { host.close() }
        let element = try host.byRole(label ? .staticText : .textArea, name: "Status").exactlyOne()
        @MainActor func fits() throws -> Bool {
            if label { return try element.textLayout.fits }
            return try element.hasTruncatedGlyphs == false
        }
        _ = try fits()
        sibling.reads = 0
        try #require(try fits())
        try #require(sibling.reads > 0)
        sibling.trigger = sibling.reads
        sibling.reads = 0
        sibling.onRead = {
            switch change {
            case .revokeAccess:
                field.denyValue = true
                text.denyValue = true
            case .rename:
                subject.setAccessibilityLabel("Changed")
            case .ignore:
                subject.setAccessibilityElement(false)
                if label { field.cell?.setAccessibilityElement(false) }
            case .enabled:
                if label {
                    field.isEnabled = false
                } else {
                    text.setAccessibilityEnabled(!text.isAccessibilityEnabled())
                }
            }
        }
        expectFailure(change == .revokeAccess ? .unsupported : .stale) { _ = try fits() }
        #expect(sibling.reads == sibling.trigger)
        try host.checkIsolation()
    }

    enum AreaChange: CaseIterable { case name, identifier, detach, hide, layoutManager }

    @Test(arguments: AreaChange.allCases)
    func aPermissionCallbackCanInvalidateGlyphInspection(_ change: AreaChange) throws {
        let area = PermissionArea(usingTextLayoutManager: false)
        area.string = "One line"
        area.setAccessibilityLabel("Notes")
        let root = NSView()
        root.addSubview(area)
        area.frame = NSRect(x: 0, y: 0, width: 280, height: 80)
        let host = try AppKitHost(root)
        defer { host.close() }
        let element = try host.byRole(.textArea, name: "Notes").exactlyOne()
        _ = try element.hasTruncatedGlyphs
        area.valueChecks = 0
        try #require(try element.hasTruncatedGlyphs == false)
        area.trigger = area.valueChecks
        area.valueChecks = 0
        area.change = { [weak area] in
            switch change {
            case .name: area?.setAccessibilityLabel("Changed")
            case .identifier: area?.setAccessibilityIdentifier("Other")
            case .detach: area?.removeFromSuperview()
            case .hide: area?.isHidden = true
            case .layoutManager: area?.textContainer?.replaceLayoutManager(NSLayoutManager())
            }
        }
        expectFailure(.stale) { _ = try element.hasTruncatedGlyphs }
        #expect(area.valueChecks >= area.trigger)
        try host.checkIsolation()
    }
}
