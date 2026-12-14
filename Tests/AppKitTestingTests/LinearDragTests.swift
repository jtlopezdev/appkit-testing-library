import AppKit
import AppKitTesting
import Testing

@MainActor
struct LinearDragTests {
    @Test(arguments: [false, true], [false, true])
    func aDragVisitsTheTransferLaneBeforeReleasingOverAnotherButton(
        flipped: Bool, singlePoint: Bool
    ) throws {
        let root = DragSurface()
        root.flipsCoordinates = flipped
        let first = DragItem(frame: NSRect(x: 40, y: 40, width: 96, height: 56))
        let second = DragItem(frame: NSRect(x: 400, y: 168, width: 96, height: 56))
        for (button, label) in [(first, "Track A"), (second, "Track B")] {
            button.setAccessibilityElement(true)
            button.setAccessibilityRole(.button)
            button.setAccessibilityLabel(label)
            button.setAccessibilityEnabled(true)
            root.addSubview(button)
        }
        let host = try AppKitHost(root, size: NSSize(width: 560, height: 320))
        defer { host.close() }
        let source = try host.getByRole(.button, name: "Track A")
        let destination = try host.getByRole(.button, name: "Track B").geometry().frame
        let end = NSPoint(x: destination.midX, y: destination.midY)
        try #require(end == NSPoint(x: 448, y: 196))

        if singlePoint {
            try source.sendMouseSequence(draggingThrough: [end], modifiers: .option)
        } else {
            try source.sendLinearDrag(to: end, steps: 12, modifiers: .option)
        }

        #expect(first.result == (singlePoint ? "Cancelled" : "Copied"))
        let steps = singlePoint ? 1 : 12
        #expect(first.events.filter { $0.type == .leftMouseDragged }.count == steps)
        #expect(first.events.first?.type == .leftMouseDown)
        #expect(first.events.last?.type == .leftMouseUp)
        #expect(second.events.isEmpty)
        #expect(first.events.allSatisfy { $0.window === root.window })
        #expect(first.events.allSatisfy { $0.modifierFlags == .option && $0.clickCount == 1 })
        #expect(first.events.map(\.pressure) == Array(repeating: 1, count: steps + 1) + [0])
        let positions = first.events.map { root.convert($0.locationInWindow, from: nil) }
        #expect(positions.first == NSPoint(x: 88, y: 68))
        #expect(positions.last == end)
        #expect(positions.dropLast().last == end)
        for (index, point) in positions.dropLast().enumerated() {
            let fraction = CGFloat(index) / CGFloat(steps)
            #expect(abs(point.x - (88 + 360 * fraction)) < 0.001)
            #expect(abs(point.y - (68 + 128 * fraction)) < 0.001)
        }
        try host.checkIsolation()
    }

    @Test func anInvalidLinearDragDoesNotArmTheButton() throws {
        let root = NSView()
        let view = MouseButton(frame: NSRect(x: 20, y: 20, width: 100, height: 40))
        root.addSubview(view)
        let host = try AppKitHost(root, size: NSSize(width: 300, height: 200))
        defer { host.close() }
        let item = try host.getByRole(.button)
        let end = NSPoint(x: 280, y: 155)
        for steps in [Int.min, -1, 0, 257, Int.max] {
            expectFailure(.unsupported) { try item.sendLinearDrag(to: end, steps: steps) }
        }
        for point in [
            NSPoint(x: -1, y: 30), NSPoint(x: 70, y: 40), NSPoint(x: 21, y: 230),
            NSPoint(x: CGFloat.nan, y: 20), NSPoint(x: 30, y: CGFloat.infinity),
        ] {
            expectFailure(.unsupported) { try item.sendLinearDrag(to: point, steps: 3) }
        }
        expectFailure(.unsupported) { try item.sendLinearDrag(to: end, steps: 4, modifiers: .control) }
        #expect(view.events.isEmpty && !view.armed)
        try host.checkIsolation()
    }

    @Test(arguments: [1, 2, 16, 256])
    func theLastDragAndReleaseUseTheRequestedPosition(_ steps: Int) throws {
        let root = NSView()
        let view = MouseButton(frame: NSRect(x: 200, y: 140, width: 100, height: 40))
        root.addSubview(view)
        let host = try AppKitHost(root, size: NSSize(width: 320, height: 220))
        defer { host.close() }
        let item = try host.getByRole(.button)
        let end = NSPoint(x: 10.25, y: 20.625)
        try item.sendLinearDrag(to: end, steps: steps, modifiers: [.shift, .option])
        try #require(view.events.count == steps + 2)
        #expect(view.events.allSatisfy { $0.modifierFlags == [.shift, .option] })
        #expect(view.events.suffix(2).allSatisfy { root.convert($0.locationInWindow, from: nil) == end })
        #expect(view.actions == 0 && view.exited)
        try host.checkIsolation()
    }

    @Test func aLayoutChangeDuringMotionStopsBeforeTheNextPoint() throws {
        let root = NSView()
        let view = MouseButton(frame: NSRect(x: 20, y: 20, width: 100, height: 40))
        root.addSubview(view)
        let host = try AppKitHost(root, size: NSSize(width: 300, height: 200))
        defer { host.close() }
        let item = try host.getByRole(.button)
        view.didReceive = { [weak root] type in
            if type == .leftMouseDragged { root?.setBoundsOrigin(NSPoint(x: 8, y: 0)) }
        }
        expectFailure(.stale) { try item.sendLinearDrag(to: NSPoint(x: 250, y: 70), steps: 6) }
        #expect(view.events.map(\.type) == [.leftMouseDown, .leftMouseDragged])
        #expect(view.actions == 0)
        try host.checkIsolation()
    }
}

private final class DragSurface: NSView {
    var flipsCoordinates = false
    override var isFlipped: Bool { flipsCoordinates }
}

private final class DragItem: NSView, LocalMouseEventTarget {
    private(set) var events: [NSEvent] = []
    private(set) var result = "Idle"
    private var enteredLane = false

    override func mouseDown(with event: NSEvent) {
        events.append(event)
        enteredLane = false
        result = "Pending"
    }

    override func mouseDragged(with event: NSEvent) {
        events.append(event)
        guard let superview else { return }
        let location = superview.convert(event.locationInWindow, from: nil)
        if (208...328).contains(location.x) { enteredLane = true }
    }

    override func mouseUp(with event: NSEvent) {
        events.append(event)
        guard let superview else { return }
        let location = superview.convert(event.locationInWindow, from: nil)
        guard enteredLane && location.x > 400 else {
            result = "Cancelled"
            return
        }
        result = event.modifierFlags.contains(.option) ? "Copied" : "Moved"
    }
}
