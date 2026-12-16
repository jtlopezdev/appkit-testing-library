import AppKit
import AppKitTesting
import Testing

@MainActor
struct DragTimingTests {
    private enum Action: String, CaseIterable {
        case click = "clicks"
        case doubleClick = "double-clicks"
        case drag = "drags of 18 events"
    }

    @Test func measureDragsAcrossFormSizes() async throws {
        let extended = ProcessInfo.processInfo.environment["APPKIT_TESTING_MEASURE"] == "1"
        let path = (1...16).map { NSPoint(x: 28 + 4 * $0, y: 30) }
        for count in (extended ? [8, 40, 160] : [8]) {
            let panel = NSView()
            for index in 0..<count {
                let label = NSTextField(labelWithString: "Field \(index)")
                label.frame = NSRect(
                    x: 8 + 128 * (index % 8), y: 52 + 20 * (index / 8), width: 120, height: 18)
                panel.addSubview(label)
            }
            let button = Track(frame: NSRect(x: 10, y: 10, width: 130, height: 40))
            button.setAccessibilityElement(true)
            button.setAccessibilityRole(.button)
            button.setAccessibilityLabel("Drag")
            button.setAccessibilityEnabled(true)
            panel.addSubview(button)
            let host = try AppKitHost(panel, size: NSSize(width: 1040, height: 60 + 20 * (count / 8)))
            defer { host.close() }
            try #require(try host.byRole(.staticText).oneOrMore().count == count)
            let item = try host.byRole(.button, name: "Drag").exactlyOne()
            try #require(try item.geometry().isCenterHittable)
            let center = NSPoint(x: 75, y: 30)
            let drag = [center] + path + [try #require(path.last)]
            let actions = Action.allCases
            var times: [Action: [Double]] = [:]
            var releases = 0
            for n in 0...(extended ? 21 : 2) {
                // Rotate which sequence runs first. Drop the first of each.
                for index in actions.indices {
                    let action = actions[(index + n) % actions.count]
                    button.points.removeAll(keepingCapacity: true)
                    button.hits = 0
                    let start = ContinuousClock.now
                    switch action {
                    case .click: try item.sendMouseSequence()
                    case .doubleClick: try item.sendDoubleClick()
                    case .drag: try item.sendMouseSequence(draggingThrough: path)
                    }
                    let duration = start.duration(to: .now).components
                    if n > 0 {
                        times[action, default: []].append(
                            Double(duration.seconds) * 1000 + Double(duration.attoseconds) / 1e15)
                    }
                    let pairs = action == .doubleClick ? 2 : 1
                    let expected = action == .drag ? drag : Array(repeating: center, count: 2 * pairs)
                    releases += pairs
                    try #require(button.hits == 2 * pairs)
                    try #require(button.points == expected)
                    try #require(button.releases == releases)
                    try host.checkIsolation()
                    await Task.yield()
                }
            }
            if extended {
                for action in actions {
                    let sorted = try #require(times[action]?.sorted())
                    try #require(sorted.count == 21)
                    let median = String(format: "%.3f", sorted[10])
                    let p95 = String(format: "%.3f", sorted[19])
                    print(
                        "MEASURE  \(count) labels, 21 warm \(action.rawValue), median \(median) ms, p95 \(p95) ms"
                    )
                }
            }
        }
    }

    private final class Track: NSView, LocalMouseEventTarget {
        var points: [NSPoint] = []
        var releases = 0
        var hits = 0

        override func hitTest(_ point: NSPoint) -> NSView? {
            hits += 1
            return super.hitTest(point)
        }

        override func mouseDown(with event: NSEvent) { points.append(event.locationInWindow) }
        override func mouseDragged(with event: NSEvent) { points.append(event.locationInWindow) }
        override func mouseUp(with event: NSEvent) {
            points.append(event.locationInWindow)
            releases += 1
        }
    }
}
