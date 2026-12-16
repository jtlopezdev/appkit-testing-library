import AppKit
import AppKitTesting
import Testing

@MainActor
struct ArchiveDrawingTests {
    @Test func anOpaqueCoverCanPassHitTestingButFailDrawing() throws {
        let pane = ArchivePane(fault: .archiveHealthy)
        let host = try AppKitHost(pane, size: ArchivePane.size)
        defer { host.close() }
        let window = try #require(pane.view.window)
        let action = try host.byRole(.button, name: "Archive invoice").exactlyOne()
        let frame = try action.geometry().frame
        let cover = Cover(frame: frame)
        pane.view.addSubview(cover)
        try #require(try action.geometry().isCenterHittable)
        try action.sendMouseSequence()
        #expect(try host.byRole(.staticText, identifier: "status").read().value == "Archived 1 Invoice")
        #expect(try host.byRole(.staticText, identifier: "highlight").read().value == "Idle")
        let drawing = ArchiveDrawing()
        #expect(throws: Discrepancy.self) {
            try drawing.observe("click", fault: .archiveHealthy, in: host, window: window)
        }
        #expect(drawing.samples.isEmpty)
        cover.removeFromSuperview()
        try drawing.observe("uncovered", fault: .archiveHealthy, in: host, window: window)
        #expect(drawing.samples.map(\.fill) == ["light"])
        try host.checkIsolation()
    }

    @Test func anIdleLabelCanConcealAStuckHighlight() throws {
        let pane = ArchivePane(fault: .stuckHighlight)
        let host = try AppKitHost(pane, size: ArchivePane.size)
        defer { host.close() }
        let window = try #require(pane.view.window)
        let action = try host.byRole(.button, identifier: "archiveAction").exactlyOne()
        let frame = try action.geometry().frame
        let button = try #require(
            pane.view.subviews.compactMap { $0 as? ArchiveButton }.first { $0.frame == frame })
        // Drop the label update only in this local test fixture.
        button.changed = nil
        try action.sendMouseSequence()
        #expect(try host.byRole(.staticText, identifier: "highlight").read().value == "Idle")
        let drawing = ArchiveDrawing()
        try drawing.observe("click", fault: .stuckHighlight, in: host, window: window)
        #expect(drawing.samples.map(\.fill) == ["blue"])
        try host.checkIsolation()
    }

    @Test func forcedDrawingCanMaskAForgottenRedrawRequest() throws {
        let button = MissingRedraw()
        button.setAccessibilityElement(true)
        button.setAccessibilityRole(.button)
        button.setAccessibilityLabel("Flag")
        button.setAccessibilityIdentifier("archiveAction")
        button.setAccessibilityEnabled(true)
        let host = try AppKitHost(button, size: NSSize(width: 200, height: 48))
        defer { host.close() }
        let window = try #require(button.window)
        let drawing = ArchiveDrawing()
        try drawing.observe("initial", fault: .archiveHealthy, in: host, window: window)
        let before = button.paints
        try #require(before > 0)
        try host.byRole(.button, name: "Flag").exactlyOne().sendMouseSequence()
        try #require(button.selected && button.paints == before)
        #expect(button.redrawRequests == 0)
        try drawing.observe("click", fault: .archiveHealthy, in: host, window: window)
        #expect(drawing.samples.map(\.fill) == ["light", "blue"])
        #expect(button.paints > before)
        try host.checkIsolation()
    }

    @Test func rejectEvenOneAmbiguousOrTransparentPixel() throws {
        func bitmap(_ width: Int) throws -> NSBitmapImageRep {
            try #require(
                NSBitmapImageRep(
                    bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: 24, bitsPerSample: 8,
                    samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .calibratedRGB,
                    bytesPerRow: 0, bitsPerPixel: 0))
        }
        let small = try bitmap(10)
        #expect(throws: Discrepancy.self) { try ArchiveDrawing.classify(small) }
        let image = try bitmap(100)
        let white = [255, 255, 255, 255]
        let blue = [0, 0, 255, 255]
        for (var color, name) in [(white, "light"), (blue, "blue")] {
            let translucent = color.map { min(254, $0) }
            for x in 8...12 {
                for y in 10...14 { image.setPixel(&color, atX: x, y: y) }
            }
            #expect(try ArchiveDrawing.classify(image) == name)
            for x in 8...12 {
                for y in 10...14 {
                    for var changed in [
                        [0, 0, 0, 0], [255, 0, 0, 255], name == "light" ? blue : white, translucent,
                    ] {
                        image.setPixel(&changed, atX: x, y: y)
                        #expect(throws: Discrepancy.self) { try ArchiveDrawing.classify(image) }
                    }
                    image.setPixel(&color, atX: x, y: y)
                }
            }
            #expect(try ArchiveDrawing.classify(image) == name)
        }
    }

    @Test func theLocalFillIsIndependentOfTheStateLabelAndTheSavedReport() throws {
        let monitor = DesktopMonitor()
        defer { monitor.stop() }
        let drawing = ArchiveDrawing()
        let driver = HiddenDriver()
        for fault in Fault.allCases where fault.workflow == .archive {
            let start = drawing.samples.count
            let run = try driver.exerciseArchive(fault, monitor: monitor, drawing: drawing)
            try #require(run.checks == expectedArchive(fault).checks)
            #expect(run.visibleFill == nil)
            let batch = drawing.samples.dropFirst(start)
            #expect(batch.map(\.fault) == Array(repeating: fault, count: 4))
            #expect(batch.map(\.step) == ["initial", "outside", "click", "inside"])
            let colors =
                fault == .stuckHighlight
                ? ["light", "blue", "blue", "blue"] : ["light", "light", "light", "light"]
            #expect(batch.map(\.fill) == colors)
            try monitor.check()
        }
        #expect(drawing.samples.count == 32)
    }
}

private final class Cover: NSView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func draw(_ dirtyRect: NSRect) {
        NSColor.red.setFill()
        bounds.fill()
    }
}

private final class MissingRedraw: NSView, LocalMouseEventTarget {
    var selected = false
    var paints = 0
    var redrawRequests = 0

    override func mouseDown(with event: NSEvent) {}
    override func mouseUp(with event: NSEvent) {
        redrawRequests = 0
        selected.toggle()
        // Deliberately omit needsDisplay = true.
    }

    override var needsDisplay: Bool {
        get { super.needsDisplay }
        set {
            if newValue { redrawRequests += 1 }
            super.needsDisplay = newValue
        }
    }

    override func setNeedsDisplay(_ invalidRect: NSRect) {
        redrawRequests += 1
        super.setNeedsDisplay(invalidRect)
    }

    override func draw(_ dirtyRect: NSRect) {
        paints += 1
        (selected ? NSColor.blue : NSColor.white).setFill()
        bounds.fill()
    }
}
