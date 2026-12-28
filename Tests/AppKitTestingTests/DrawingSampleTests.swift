// SPDX-FileCopyrightText: 2026 AppKitTesting contributors
// SPDX-License-Identifier: MPL-2.0

import AppKit
import AppKitTesting
import Testing

@MainActor
struct DrawingSampleTests {
    @Test func theLastIsolationReadCannotDirtyTheBaselineBeforeTheAction() throws {
        _ = NSApplication.shared
        func trial(at index: Int?) throws -> Int {
            let window = BoundaryWindow()
            defer { window.close() }
            let mark = Mark()
            mark.wantsLayer = true
            window.contentView?.addSubview(mark)
            let host = try AppKitHost(window: window)
            defer { host.close() }
            let image = try host.byRole(.image, name: "State").exactlyOne()
            _ = try image.sampleDrawing()
            var calls = 0
            var reads = 0
            var dirty = false
            window.arm(at: index) {
                mark.needsDisplay = true
                dirty = true
            }
            defer { window.disarm() }
            func run() throws -> [Bool] {
                try host.observeLayerInvalidation(of: [image]) {
                    calls += 1
                    reads = window.reads
                }
            }
            if index == nil {
                #expect(try run() == [false])
                #expect(calls == 1)
            } else {
                expectFailure(.rejected) { _ = try run() }
                #expect(dirty && calls == 0)
            }
            return reads
        }
        let lastRead = try trial(at: nil)
        try #require(lastRead > 0)
        _ = try trial(at: lastRead)
    }

    @Test func aForcedRedrawCanConcealAMissedInvalidation() throws {
        let root = Canvas()
        let current = Mark()
        let stale = Mark()
        stale.setFrameOrigin(NSPoint(x: 140, y: 20))
        current.wantsLayer = true
        stale.wantsLayer = true
        root.addSubview(current)
        root.addSubview(stale)
        let host = try AppKitHost(root)
        defer { host.close() }
        let marks = try host.byRole(.image, name: "State").all()
        try #require(marks.count == 2)
        let point = NSPoint(x: 0.25, y: 0.25)
        let before = try marks.map { try $0.sampleDrawing(at: point) }
        let paints = [current.paints, stale.paints]
        var calls = 0
        let pending = try host.observeLayerInvalidation(of: marks) {
            calls += 1
            current.changed = true
            stale.changed = true
            current.needsDisplay = true
        }
        #expect(calls == 1)
        #expect(pending == [true, false])
        #expect([current.paints, stale.paints] == paints)
        let after = try marks.map { try $0.sampleDrawing(at: point) }
        #expect(after[0] == after[1])
        #expect(before[0] != after[0] && before[1] != after[1])
    }

    @Test func dirtyDuplicateAndForeignLayersCannotProduceAPositiveSignal() throws {
        let mark = Mark()
        mark.wantsLayer = true
        let host = try AppKitHost(mark)
        defer { host.close() }
        let other = try AppKitHost(Mark())
        defer { other.close() }
        let image = try host.byRole(.image, name: "State").exactlyOne()
        var calls = 0
        _ = try image.sampleDrawing()
        expectFailure(.unsupported) { _ = try host.observeLayerInvalidation(of: []) { calls += 1 } }
        expectFailure(.unsupported) {
            _ = try host.observeLayerInvalidation(of: [image, image]) { calls += 1 }
        }
        expectFailure(.isolation) {
            _ = try other.observeLayerInvalidation(of: [image]) { calls += 1 }
        }
        mark.needsDisplay = true
        expectFailure(.rejected) { _ = try host.observeLayerInvalidation(of: [image]) { calls += 1 } }
        #expect(calls == 0)
    }

    @Test func invalidationIsBoundToTheOriginalGeometryAndLifetime() throws {
        let root = Canvas()
        let mark = Mark()
        mark.wantsLayer = true
        root.addSubview(mark)
        let host = try AppKitHost(root)
        defer { host.close() }
        let image = try host.byRole(.image, name: "State").exactlyOne()
        _ = try image.sampleDrawing()
        expectFailure(.stale) {
            _ = try host.observeLayerInvalidation(of: [image]) { mark.setFrameOrigin(.zero) }
        }
        _ = try image.sampleDrawing()
        expectFailure(.closed) {
            _ = try host.observeLayerInvalidation(of: [image]) { host.close() }
        }
    }

    @Test func aSecureFieldCannotBeSampledDirectly() throws {
        let field = NSSecureTextField(string: "synthetic")
        field.setAccessibilityLabel("Password")
        let host = try AppKitHost(field)
        defer { host.close() }
        let password = try host.byRole(.textField, name: "Password").exactlyOne()
        expectFailure(.unsupported) { _ = try password.sampleDrawing() }
    }

    @Test(arguments: [false, true])
    func coordinatesStartAtTheVisibleTopLeftOfTheFullFrame(flipped: Bool) throws {
        let root = Canvas()
        root.drawFlipped = flipped
        let mark = Mark()
        root.addSubview(mark)
        let host = try AppKitHost(root, size: NSSize(width: 160, height: 110))
        defer { host.close() }
        let image = try host.byRole(.image, name: "State").exactlyOne()
        let upper = try image.sampleDrawing(at: NSPoint(x: 0.2, y: 0.25), radius: 2)
        #expect(upper.count == 25)
        #expect(upper.allSatisfy { $0.red > 0.75 && $0.red - $0.blue > 0.5 && $0.alpha == 1 })
        let lower = try image.sampleDrawing(at: NSPoint(x: 0.2, y: 0.75))
        #expect(lower.count == 1)
        #expect(lower.first?.blue ?? 0 > 0.75)
        let right = try image.sampleDrawing(at: NSPoint(x: 0.8, y: 0.25))
        #expect(right.first?.green ?? 0 > 0.75)
        let edge = try image.sampleDrawing(at: NSPoint(x: 0.25, y: 0.5), radius: 2)
        #expect(edge.prefix(5).allSatisfy { $0.red - $0.blue > 0.5 })
        #expect(edge.suffix(5).allSatisfy { $0.blue - $0.red > 0.5 })
        try host.checkIsolation()
    }

    @Test func aCoverCanLeaveNameAndHitUnchangedButHideTheSignal() throws {
        let root = Canvas()
        let mark = Mark()
        root.addSubview(mark)
        let host = try AppKitHost(root)
        defer { host.close() }
        let image = try host.byRole(.image, name: "State").exactlyOne()
        let point = NSPoint(x: 0.25, y: 0.25)
        let before = try image.sampleDrawing(at: point)
        let cover = Cover(frame: mark.frame)
        root.addSubview(cover)
        try #require(try image.geometry.centerHit == .target)
        let covered = try image.sampleDrawing(at: point)
        #expect(covered != before)
        #expect(covered.first?.red ?? 1 < 0.1)
        cover.removeFromSuperview()
        #expect(try image.sampleDrawing(at: point) == before)
    }

    @Test func invalidOrClippedPatchesNeverDraw() throws {
        let root = Canvas()
        let mark = Mark()
        root.addSubview(mark)
        let host = try AppKitHost(root)
        defer { host.close() }
        let image = try host.byRole(.image, name: "State").exactlyOne()
        for radius in [-1, Int.max] {
            expectFailure(.unsupported) { _ = try image.sampleDrawing(radius: radius) }
        }
        for x in [CGFloat.nan, .infinity, -0.01, 1] {
            expectFailure(.unsupported) { _ = try image.sampleDrawing(at: NSPoint(x: x, y: 0.5)) }
        }
        expectFailure(.notHittable) { _ = try image.sampleDrawing(at: .zero, radius: 1) }
        mark.setFrameOrigin(NSPoint(x: -50, y: 10))
        expectFailure(.notHittable) { _ = try image.sampleDrawing() }
        #expect(mark.paints == 0)
    }

    @Test func drawingCallbacksCannotMoveTheOriginalOrCloseItsHostSilently() throws {
        let root = Canvas()
        let mark = Mark()
        root.addSubview(mark)
        let host = try AppKitHost(root)
        defer { host.close() }
        let image = try host.byRole(.image, name: "State").exactlyOne()
        mark.onPaint = { [weak mark] in mark?.setFrameOrigin(NSPoint(x: 30, y: 20)) }
        expectFailure(.stale) { _ = try image.sampleDrawing() }
        let afterDrawing = mark.paints
        #expect(afterDrawing > 0)
        root.onAllocate = { host.close() }
        expectFailure(.closed) { _ = try image.sampleDrawing() }
        #expect(mark.paints == afterDrawing)
    }
}

private final class Canvas: NSView {
    var drawFlipped = false
    override var isFlipped: Bool { drawFlipped }
    var onAllocate: (() -> Void)?
    override func bitmapImageRepForCachingDisplay(in rect: NSRect) -> NSBitmapImageRep? {
        let bitmap = super.bitmapImageRepForCachingDisplay(in: rect)
        let body = onAllocate
        onAllocate = nil
        body?()
        return bitmap
    }
}

private final class Mark: NSView {
    var paints = 0
    var changed = false
    var onPaint: (() -> Void)?
    init() {
        super.init(frame: NSRect(x: 20, y: 20, width: 80, height: 60))
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
        setAccessibilityLabel("State")
    }
    required init?(coder: NSCoder) { nil }

    override func draw(_ dirtyRect: NSRect) {
        paints += 1
        NSColor(srgbRed: 0, green: 0, blue: 1, alpha: 1).setFill()
        bounds.fill()
        NSColor(srgbRed: changed ? 0 : 1, green: 0, blue: 0, alpha: 1).setFill()
        NSRect(x: 0, y: 30, width: 40, height: 30).fill()
        NSColor(srgbRed: 0, green: 1, blue: 0, alpha: 1).setFill()
        NSRect(x: 40, y: 30, width: 40, height: 30).fill()
        let body = onPaint
        onPaint = nil
        body?()
    }
}

private final class Cover: NSView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func draw(_ dirtyRect: NSRect) {
        NSColor.black.setFill()
        bounds.fill()
    }
}
