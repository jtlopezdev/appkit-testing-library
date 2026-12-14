import AppKit
import AppKitTesting
import Testing

@MainActor
struct DragTimingTests {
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
            try #require(try host.getAllByRole(.staticText).count == count)
            let item = try host.getByRole(.button, name: "Drag")
            try #require(try item.geometry().isCenterHittable)
            let expected = [NSPoint(x: 75, y: 30)] + path + [try #require(path.last)]
            var times: [Double] = []
            for n in 0...(extended ? 21 : 2) {
                button.points.removeAll(keepingCapacity: true)
                let start = ContinuousClock.now
                try item.sendMouseSequence(draggingThrough: path)
                let duration = start.duration(to: .now).components
                if n > 0 {
                    times.append(Double(duration.seconds) * 1000 + Double(duration.attoseconds) / 1e15)
                }
                try #require(button.points == expected)
                try #require(button.releases == n + 1)
                try host.checkIsolation()
                await Task.yield()
            }
            if extended {
                let sorted = times.sorted()
                try #require(sorted.count == 21)
                let median = String(format: "%.3f", sorted[10])
                let p95 = String(format: "%.3f", sorted[19])
                print(
                    "MEASURE  \(count) labels, 21 warm drags of 18 events, median \(median) ms, p95 \(p95) ms"
                )
            }
        }
    }

    private final class Track: NSView, LocalMouseEventTarget {
        var points: [NSPoint] = []
        var releases = 0
        override func mouseDown(with event: NSEvent) { points.append(event.locationInWindow) }
        override func mouseDragged(with event: NSEvent) { points.append(event.locationInWindow) }
        override func mouseUp(with event: NSEvent) {
            points.append(event.locationInWindow)
            releases += 1
        }
    }
}
