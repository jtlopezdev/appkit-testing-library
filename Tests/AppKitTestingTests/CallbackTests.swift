import AppKit
import AppKitTesting
import Testing

private final class ChangingClip: NSTextField {
    var reads = 0
    var onRead: (() -> Void)?

    override var visibleRect: NSRect {
        let rect = super.visibleRect
        reads += 1
        if reads == 2 { onRead?() }
        return rect
    }
}

private final class RestrictedArea: NSTextView {
    override func isAccessibilitySelectorAllowed(_ selector: Selector) -> Bool {
        if selector == #selector(NSAccessibilityProtocol.accessibilityValue) { return false }
        return super.isAccessibilitySelectorAllowed(selector)
    }
}

@MainActor
struct CallbackTests {
    @Test(arguments: [true, false])
    func readingTheNeighborCanInvalidateTheFirstElement(remove: Bool) throws {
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
        let next = try AppKitHost(NSView())
        defer { next.close() }
        #expect(try recorder.messages(in: next).isEmpty)
    }
}

extension CallbackTests {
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
