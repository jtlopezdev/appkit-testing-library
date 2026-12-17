import AppKit
import AppKitTesting
import Testing

@MainActor
struct ButtonTrackingTests {
    // Each of these widths placed a real click just outside a checkbox that
    // still tracked the mathematical center. Check the two native readings
    // before drawing any conclusion from the quiet action.
    @Test(arguments: [81.0, 81.5, 179, 179.5, 97, 97.5, 153, 153.5, 102, 134, 134.5, 114, 114.5])
    func aWholePointClickCanMissATrackableCenter(width: Double) throws {
        let small = [97, 114, 153].contains(Int(width))
        let shifted = [102, 114, 134].contains(Int(width))
        let title =
            switch Int(width) {
            case 81: "Pin"
            case 97: "Alerts"
            case 102: "Save"
            case 114, 134: "Archive"
            default: "Application"
            }
        let panel = TrackingPanel()
        let box = NSButton(checkboxWithTitle: title, target: panel, action: #selector(TrackingPanel.changed))
        // The measured clicks rounded up at the right edge of a left-to-right checkbox.
        box.userInterfaceLayoutDirection = .leftToRight
        if small {
            box.controlSize = .small
            box.font = .systemFont(ofSize: NSFont.systemFontSize(for: .small))
        }
        box.sizeToFit()
        let previous = box.frame.height == (small ? 16 : 18)
        try #require(previous || box.frame.height == (small ? 14 : 16))
        let narrower = small && previous
        box.frame.origin = NSPoint(x: shifted ? 14.5 : 14, y: 16)
        if shifted { box.frame.size.height = 30 }
        panel.addSubview(box)
        let host = try AppKitHost(panel)
        defer { host.close() }

        // In the previous design a small checkbox tracks one point less.
        // Keep the original width and straddle that earlier edge as well.
        let window = try #require(panel.window)
        let fractionalEdge = shifted && previous && window.backingScaleFactor == 1
        let edge = width - (narrower ? 2 : 0)
        var spans = narrower ? [width, edge] : [width]
        // On the 1x macOS 15 runner, the half-point origin puts the center
        // outside the cell. Also check a center just inside the tracking area.
        if fractionalEdge {
            // Save tracked x = 65.0625 and missed x = 65.125.
            spans.append(title == "Save" ? 101.125 : edge.rounded(.down) - 0.5)
        }
        for span in spans {
            box.frame.size.width = span
            let item = try host.byRole(.checkBox, name: title).exactlyOne()
            let center = box.convert(NSPoint(x: box.bounds.midX, y: box.bounds.midY), to: nil)
            let received = NSPoint(x: center.x.rounded(.up), y: center.y)
            let left = NSPoint(x: center.x.rounded(.down), y: center.y)
            if fractionalEdge { try #require(try tracks(box, at: left) == (span <= edge)) }
            if fractionalEdge && title == "Save" && span < edge {
                try #require(try !tracks(box, at: NSPoint(x: 65.125, y: center.y)))
            }
            try #require(try tracks(box, at: center) == (fractionalEdge ? span < edge : span == edge))
            try #require(try !tracks(box, at: received))
            #expect(try item.geometry.centerHit == .missed)
            expectFailure(.notHittable) { try item.press(requiringCenterHit: true) }
            #expect(box.state == .off)
            #expect(panel.actions == 0)
            #expect(try host.byRole(.checkBox, name: title).read().checkState == .off)
            try host.checkIsolation()
        }
    }

    @Test(arguments: [nil, 78.5, 80.5] as [CGFloat?])
    func anUnambiguousCenterStillSendsOneAction(width: CGFloat?) throws {
        let panel = TrackingPanel()
        let box = NSButton(checkboxWithTitle: "Pin", target: panel, action: #selector(TrackingPanel.changed))
        box.sizeToFit()
        let shifted = box.frame.height == 18
        try #require(shifted || box.frame.height == 16)
        box.frame.origin = NSPoint(x: 14, y: 16)
        if let width { box.frame.size.width = width }
        panel.addSubview(box)
        let host = try AppKitHost(panel)
        defer { host.close() }
        let pin = host.byRole(.checkBox, name: "Pin")
        let window = try #require(panel.window)
        let reported = window.convertFromScreen(box.accessibilityFrame())
        let native = box.convert(box.bounds, to: nil)
        try #require(reported.midX - native.midX == (shifted ? 1 : 0))
        try #require(try tracks(box, at: NSPoint(x: native.midX, y: native.midY)))
        let expected = !shifted || width != 80.5
        try #require(try tracks(box, at: NSPoint(x: reported.midX, y: reported.midY)) == expected)
        #expect(try pin.exactlyOne().geometry.centerHit == (expected ? .target : .missed))
        if expected {
            try pin.exactlyOne().press(requiringCenterHit: true)
        } else {
            expectFailure(.notHittable) { try pin.exactlyOne().press(requiringCenterHit: true) }
        }
        #expect(box.state == (expected ? .on : .off))
        #expect(panel.actions == (expected ? 1 : 0))
        #expect(try pin.read().checkState == (expected ? .on : .off))
        try host.checkIsolation()
    }

    @Test(arguments: [0, 1, 2, 3], [1, 2])
    func aCellMustTrackEveryNearestPointAtBothChecks(corner: Int, pass: Int) throws {
        let panel = TrackingPanel()
        let cell = TrackingCell(textCell: "Apply")
        let box = makeButton(in: panel, cell: cell, origin: NSPoint(x: 14.5, y: 16.5))
        let host = try AppKitHost(panel)
        defer { host.close() }
        let item = try host.byRole(.button, name: "Apply").exactlyOne()
        let center = box.convert(NSPoint(x: 50, y: 12), to: nil)
        let blocked = NSPoint(
            x: center.x + (corner.isMultiple(of: 2) ? -0.5 : 0.5),
            y: center.y + (corner < 2 ? -0.5 : 0.5))
        try #require(blocked.x.rounded() == blocked.x && blocked.y.rounded() == blocked.y)
        cell.test = { point in
            point != blocked || cellCount(cell.points, at: point) < pass
        }
        defer { cell.test = nil }
        expectFailure(.notHittable) { try item.press(requiringCenterHit: true) }
        #expect(cellCount(cell.points, at: center) == pass)
        #expect(cellCount(cell.points, at: blocked) == pass)
        #expect(cell.points.last == blocked)
        #expect(panel.actions == 0)
        try host.checkIsolation()
    }

    @Test(arguments: [false, true])
    func onlyNearestWholePointsAreNeededForAFractionalWindowPosition(strict: Bool) throws {
        let panel = TrackingPanel()
        let cell = TrackingCell(textCell: "Apply")
        let box = makeButton(in: panel, cell: cell, origin: NSPoint(x: 14.25, y: 16.75))
        let host = try AppKitHost(panel)
        defer { host.close() }
        let item = try host.byRole(.button, name: "Apply").exactlyOne()
        let center = box.convert(NSPoint(x: 50, y: 12), to: nil)
        let nearest = NSPoint(x: center.x - 0.25, y: center.y + 0.25)
        try #require(nearest.x == nearest.x.rounded() && nearest.y == nearest.y.rounded())
        cell.test = { $0 == center || $0 == nearest }
        try item.press(requiringCenterHit: strict)
        #expect(panel.actions == 1)
        #expect(cell.points == (strict ? [center, nearest, center, nearest] : []))
        try host.checkIsolation()
    }

    @Test(arguments: [false, true])
    func aWholePointCenterGetsOneProbePerPass(block: Bool) throws {
        let panel = TrackingPanel()
        let cell = TrackingCell(textCell: "Apply")
        let box = makeButton(in: panel, cell: cell, origin: NSPoint(x: 14, y: 16))
        let host = try AppKitHost(panel)
        defer { host.close() }
        let item = try host.byRole(.button, name: "Apply").exactlyOne()
        let center = box.convert(NSPoint(x: 50, y: 12), to: nil)
        try #require(center.x.rounded() == center.x && center.y.rounded() == center.y)
        cell.test = { _ in !block }
        if block {
            expectFailure(.notHittable) { try item.press(requiringCenterHit: true) }
        } else {
            try item.press(requiringCenterHit: true)
        }
        #expect(cell.points == (block ? [center] : [center, center]))
        #expect(panel.actions == (block ? 0 : 1))
        try host.checkIsolation()
    }

    @Test(arguments: 0..<12, [false, true])
    func anOverlayCanRedirectAClickPastTheTrackingArea(_ index: Int, alignCenters: Bool) throws {
        let widths: [CGFloat] = [
            80.5, 114.5, 178.5, 68.5, 96.5, 152.5, 81.5, 113.5, 179.5, 67.5, 97.5, 153.5,
        ]
        let title = ["Pin", "Alerts", "Application"][index % 3]
        let small = index % 6 >= 3
        let tall = index >= 6
        for hasCover in [false, true] {
            let panel = TrackingPanel()
            let action = #selector(TrackingPanel.changed)
            let box: NSButton
            if alignCenters {
                let aligned = TrackingButton(checkboxWithTitle: title, target: panel, action: action)
                aligned.reportedShift = .zero
                box = aligned
            } else {
                box = NSButton(checkboxWithTitle: title, target: panel, action: action)
            }
            // These offsets cover the neighbor to the left of a measured right edge.
            box.userInterfaceLayoutDirection = .leftToRight
            if small {
                box.controlSize = .small
                box.font = .systemFont(ofSize: NSFont.systemFontSize(for: .small))
            }
            box.sizeToFit()
            let previous = box.frame.height == (small ? 16 : 18)
            try #require(previous || box.frame.height == (small ? 14 : 16))
            // Preserve every stock input. In the aligned fixture, move the
            // midpoint back by one point to reach the earlier small-cell edge.
            let width = widths[index] - (alignCenters && previous && small ? 2 : 0)
            box.frame = NSRect(
                x: tall ? 14.5 : 14, y: 16, width: width, height: tall ? 30 : small ? 14 : 16)
            panel.addSubview(box)
            let cover = NSView(
                frame: NSRect(x: box.frame.midX - 85.125, y: 16, width: 85, height: box.frame.height))
            if hasCover { panel.addSubview(cover) }
            let host = try AppKitHost(panel)
            defer { host.close() }
            let window = try #require(panel.window)
            // At 1x, compare the tall checkbox with its short counterpart.
            // Keep every stock width. Move the aligned fixture's center back
            // one point where the original tall fixture ran past the edge.
            let beyondEdge =
                previous && window.backingScaleFactor == 1 && tall && widths[index] > widths[index - 6]
            if alignCenters && beyondEdge {
                let outside = box.convert(NSPoint(x: box.bounds.midX, y: box.bounds.midY), to: nil)
                try #require(try !tracks(box, at: outside))
                let original = try host.byRole(.checkBox, name: title).exactlyOne()
                #expect(try original.geometry.centerHit != .target)
                expectFailure(.notHittable) { try original.press(requiringCenterHit: true) }
                #expect(panel.actions == 0 && box.state == .off)
                box.frame.size.width -= 2
                cover.frame.origin.x -= 1
            }
            let item = try host.byRole(.checkBox, name: title).exactlyOne()
            let center = box.convert(NSPoint(x: box.bounds.midX, y: box.bounds.midY), to: nil)
            let nearest = NSPoint(x: center.x - 0.25, y: center.y)
            let adjacent = NSPoint(x: center.x + 0.75, y: center.y)
            try #require(nearest.x == nearest.x.rounded())
            let parent = try #require(panel.superview)
            try #require(panel.hitTest(parent.convert(center, from: nil)) === box)
            try #require(panel.hitTest(parent.convert(nearest, from: nil)) === (hasCover ? cover : box))
            try #require(panel.hitTest(parent.convert(adjacent, from: nil)) === box)
            let tracksNative = alignCenters || !previous || (!small && !beyondEdge)
            try #require(try tracks(box, at: center) == tracksNative)
            try #require(try tracks(box, at: nearest) == tracksNative)
            try #require(try !tracks(box, at: adjacent))
            let rect = window.convertFromScreen(box.accessibilityFrame())
            let shifted = previous && !alignCenters
            try #require(rect.midX - center.x == (shifted ? (small ? 0.5 : 1) : 0))
            let expected = !hasCover && !shifted
            #expect(try item.geometry.centerHit == (expected ? .target : .missed))
            if expected {
                try item.press(requiringCenterHit: true)
            } else {
                expectFailure(.notHittable) { try item.press(requiringCenterHit: true) }
            }
            #expect(panel.actions == (expected ? 1 : 0))
            #expect(box.state == (expected ? .on : .off))
            let after = try host.byRole(.checkBox, name: title).exactlyOne()
            #expect(after.atLookup.checkState == (expected ? .on : .off))
            try host.checkIsolation()
        }
    }

    func tracks(_ box: NSButton, at point: NSPoint) throws -> Bool {
        let window = try #require(box.window)
        let cell = try #require(box.cell)
        let event = try #require(
            NSEvent.mouseEvent(
                with: .leftMouseDown, location: point, modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        return cell.hitTest(for: event, in: box.bounds, of: box).contains(.trackableArea)
    }

    enum Family: CaseIterable {
        case checkbox, radio, push, toggle

        @MainActor func makeControl() -> (NSControl, NSAccessibility.Role, NSSize) {
            let title = "Running"
            switch self {
            case .checkbox:
                return (
                    NSButton(checkboxWithTitle: title, target: nil, action: nil), .checkBox,
                    NSSize(width: 72, height: 20)
                )
            case .radio:
                return (
                    NSButton(radioButtonWithTitle: title, target: nil, action: nil), .radioButton,
                    NSSize(width: 72, height: 20)
                )
            case .push:
                return (
                    NSButton(title: title, target: nil, action: nil), .button, NSSize(width: 96, height: 28)
                )
            case .toggle:
                return (NSSwitch(), .button, NSSize(width: 38, height: 22))
            }
        }
    }

    @Test(arguments: Family.allCases, [0.25, 0.5, 0.75])
    func aCoveredNeighborStillHasAnotherTrackablePoint(kind: Family, fraction: CGFloat) throws {
        for horizontal in [false, true] {
            for obstructed in [false, true] {
                let panel = TrackingPanel()
                let (box, role, size) = kind.makeControl()
                box.setAccessibilityLabel("Running")
                box.frame = NSRect(
                    x: 114 + (horizontal ? fraction : 0), y: 14 + (horizontal ? 0 : fraction),
                    width: size.width, height: size.height)
                box.target = panel
                box.action = #selector(TrackingPanel.changed)
                panel.addSubview(box)
                let center = NSPoint(x: box.frame.midX, y: box.frame.midY)
                let nearest = NSPoint(x: center.x.rounded(), y: center.y.rounded())
                let distance: CGFloat = obstructed ? 0.125 : 0.625
                let edge = fraction < 0.5 ? -distance - 8 : distance
                let cover = NSView(
                    frame: NSRect(
                        x: center.x + (horizontal ? edge : -4),
                        y: center.y + (horizontal ? -4 : edge), width: 8, height: 8))
                panel.addSubview(cover)
                let host = try AppKitHost(panel)
                defer { host.close() }
                try #require(panel.hitTest(panel.convert(center, to: panel.superview)) === box)
                let receiver = panel.hitTest(panel.convert(nearest, to: panel.superview))
                try #require(receiver === (obstructed ? cover : box))
                let item = try host.byRole(role, name: "Running").exactlyOne()
                // XCUITest could reach all these controls, including cases
                // where it clicked 0.75 points away from the midpoint.
                let adjacent = NSPoint(
                    x: nearest.x + (horizontal ? (fraction < 0.5 ? 1 : -1) : 0),
                    y: nearest.y + (horizontal ? 0 : (fraction < 0.5 ? 1 : -1)))
                try #require(panel.hitTest(panel.convert(adjacent, to: panel.superview)) === box)
                // In the previous design the reported center can be under
                // the cover even when both of the native points are clear.
                var covered = false
                if let button = box as? NSButton {
                    let window = try #require(panel.window)
                    let rect = window.convertFromScreen(button.accessibilityFrame())
                    let shift = NSPoint(x: rect.midX - center.x, y: rect.midY - center.y)
                    // At a vertical quarter point on the 1x macOS 15 runner,
                    // the checkbox and radio accessibility frames also move up.
                    let offsetY = !horizontal && fraction == 0.25 && window.backingScaleFactor == 1
                    let prior = kind == .push ? NSPoint(x: 0, y: 1) : NSPoint(x: 1, y: offsetY ? 1 : 0)
                    try #require(shift == .zero || shift == prior)
                    covered = shift == prior && horizontal == (kind != .push) && fraction >= 0.5
                    let reported = NSPoint(x: rect.midX, y: rect.midY)
                    let parent = try #require(panel.superview)
                    try #require(
                        panel.hitTest(parent.convert(reported, from: nil)) === (covered ? cover : box))
                }
                #expect(try item.geometry.centerHit == (covered ? .missed : .target))
                if covered {
                    expectFailure(.notHittable) { try item.press(requiringCenterHit: true) }
                } else {
                    try item.press(requiringCenterHit: true)
                }
                #expect(panel.actions == (covered ? 0 : 1))
                if kind != .push {
                    let current = try host.byRole(role, name: "Running").exactlyOne()
                    #expect(current.atLookup.checkState == (covered ? .off : .on))
                }
                try host.checkIsolation()
            }
        }
    }

    @Test(arguments: [false, true])
    func aSliverBetweenOverlaysHasNoWholePointForTheButton(vertical: Bool) throws {
        let panel = TrackingPanel()
        let cell = TrackingCell(textCell: "Apply")
        let origin = NSPoint(x: vertical ? 14 : 14.25, y: vertical ? 16.25 : 16)
        let box = makeButton(in: panel, cell: cell, origin: origin)
        let center = NSPoint(x: box.frame.midX, y: box.frame.midY)
        let covers = [-8.125, 0.125].map { shift in
            NSView(
                frame: NSRect(
                    x: center.x + (vertical ? -4 : shift),
                    y: center.y + (vertical ? shift : -4), width: 8, height: 8))
        }
        for cover in covers { panel.addSubview(cover) }
        let host = try AppKitHost(panel)
        defer { host.close() }
        cell.test = { _ in true }
        let parent = try #require(panel.superview)
        try #require(panel.hitTest(parent.convert(center, from: panel)) === box)
        for (i, offset) in [-0.25, 0.75].enumerated() {
            let point = NSPoint(
                x: center.x + (vertical ? 0 : offset),
                y: center.y + (vertical ? offset : 0))
            try #require(panel.hitTest(parent.convert(point, from: panel)) === covers[i])
        }
        let item = try host.byRole(.button, name: "Apply").exactlyOne()
        #expect(try item.geometry.centerHit != .target)
        expectFailure(.notHittable) { try item.press(requiringCenterHit: true) }
        #expect(panel.actions == 0)
        try host.checkIsolation()
    }

    enum Interruption: CaseIterable {
        case changeWindow, ignoreMouse, changeBounds, changeOrigin, changeClip, changeCell, shiftRoot
    }

    @Test(arguments: Interruption.allCases, [0, 1, 2])
    func aLostHitStopsFurtherCellProbes(change: Interruption, afterProbes: Int) throws {
        let panel = TrackingPanel()
        let cell = TrackingCell(textCell: "Apply")
        let box = makeButton(in: panel, cell: cell, origin: NSPoint(x: 14.5, y: 16.5))
        let clip = NSView(frame: NSRect(x: 0, y: 0, width: 130, height: 60))
        clip.clipsToBounds = true
        panel.addSubview(clip)
        clip.addSubview(box)
        let replacement = TrackingCell(textCell: "Apply")
        replacement.test = { _ in true }
        let host = try AppKitHost(panel)
        defer { host.close() }
        let window = try #require(panel.window)
        let other = NSView()
        let unrelated = try AppKitHost(other)
        defer { unrelated.close() }
        let item = try host.byRole(.button, name: "Apply").exactlyOne()
        box.originalRoot = panel
        // A custom frame can stay fixed while its window location changes.
        if change == .shiftRoot { box.fixedFrame = box.accessibilityFrame() }
        let interrupt = {
            switch change {
            case .changeWindow: other.addSubview(box)
            case .ignoreMouse: window.ignoresMouseEvents = true
            case .changeBounds:
                box.setBoundsSize(NSSize(width: 120, height: 30))
                box.setBoundsOrigin(NSPoint(x: -10, y: -3))
            case .changeOrigin: box.setFrameOrigin(NSPoint(x: 16.5, y: 18.5))
            case .changeClip: clip.setFrameSize(NSSize(width: 85, height: 60))
            case .changeCell: box.cell = replacement
            case .shiftRoot: panel.setBoundsOrigin(NSPoint(x: 4, y: 1))
            }
        }
        if afterProbes == 0 { panel.onHit = interrupt }
        cell.test = { _ in
            if cell.points.count == afterProbes { interrupt() }
            return true
        }
        defer {
            cell.test = nil
            panel.onHit = nil
        }
        expectFailure(.notHittable) { try item.press(requiringCenterHit: true) }
        if change == .changeClip { #expect(box.visibleRect.width < box.bounds.width) }
        #expect(cell.points.count == afterProbes)
        #expect(replacement.points.isEmpty)
        #expect(!box.convertedFromAnotherWindow)
        #expect(panel.actions == 0 && box.state == .off)
        try host.checkIsolation()
        try unrelated.checkIsolation()
    }

    func makeButton(in panel: TrackingPanel, cell: TrackingCell, origin: NSPoint) -> TrackingButton {
        let box = TrackingButton(frame: NSRect(origin: origin, size: NSSize(width: 100, height: 24)))
        box.cell = cell
        // Isolate the native midpoint unless a test supplies a second location.
        box.reportedShift = .zero
        box.activation = .zero
        cell.activation = .zero
        box.title = "Apply"
        box.target = panel
        box.action = #selector(TrackingPanel.changed)
        panel.addSubview(box)
        return box
    }
}

final class TrackingPanel: NSView {
    var onHit: (() -> Void)?
    override func hitTest(_ point: NSPoint) -> NSView? {
        let result = super.hitTest(point)
        let update = onHit
        onHit = nil
        update?()
        return result
    }

    private(set) var actions = 0
    @objc func changed() { actions += 1 }
}

func cellCount(_ points: [NSPoint], at sample: NSPoint) -> Int {
    points.filter { $0 == sample }.count
}

final class TrackingButton: NSButton {
    var denied: Selector?

    override func isAccessibilitySelectorAllowed(_ selector: Selector) -> Bool {
        selector != denied && super.isAccessibilitySelectorAllowed(selector)
    }

    var activation: NSPoint?
    var onActivation: (() -> Void)?

    override func accessibilityActivationPoint() -> NSPoint {
        let update = onActivation
        onActivation = nil
        update?()
        return activation ?? super.accessibilityActivationPoint()
    }

    var fixedFrame: NSRect?
    var reportedShift: NSPoint?
    var onRead: (() -> Void)?

    override func accessibilityFrame() -> NSRect {
        let update = onRead
        onRead = nil
        update?()
        if let fixedFrame { return fixedFrame }
        guard let window, let reportedShift else { return super.accessibilityFrame() }
        return window.convertToScreen(convert(bounds, to: nil))
            .offsetBy(dx: reportedShift.x, dy: reportedShift.y)
    }

    weak var originalRoot: NSView?
    var convertedFromAnotherWindow = false
    var watchedPoint: NSPoint?
    var convertedWatchedPoint = false

    override func convert(_ point: NSPoint, from view: NSView?) -> NSPoint {
        if view == nil, point == watchedPoint { convertedWatchedPoint = true }
        if let root = originalRoot, view == nil, root.window !== window {
            convertedFromAnotherWindow = true
        }
        return super.convert(point, from: view)
    }

    override func convert(_ rect: NSRect, to view: NSView?) -> NSRect {
        if let root = originalRoot, view === root, root.window !== window {
            convertedFromAnotherWindow = true
        }
        return super.convert(rect, to: view)
    }
}

final class TrackingCell: NSButtonCell {
    var denied: Selector?

    override func isAccessibilitySelectorAllowed(_ selector: Selector) -> Bool {
        selector != denied && super.isAccessibilitySelectorAllowed(selector)
    }

    var activation: NSPoint?
    var onActivation: (() -> Void)?

    override func accessibilityActivationPoint() -> NSPoint {
        let update = onActivation
        onActivation = nil
        update?()
        return activation ?? super.accessibilityActivationPoint()
    }

    var points = [NSPoint]()
    var test: ((NSPoint) -> Bool)?
    override func hitTest(for event: NSEvent, in cellFrame: NSRect, of controlView: NSView)
        -> NSCell.HitResult
    {
        points.append(event.locationInWindow)
        return test?(event.locationInWindow) == true ? .trackableArea : []
    }
}
