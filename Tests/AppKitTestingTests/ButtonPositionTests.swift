import AppKit
import AppKitTesting
import Testing

extension ButtonTrackingTests {
    enum LostTarget: CaseIterable { case window, cell, mouse }

    @Test(arguments: LostTarget.allCases)
    func doNotConvertCellPointsAfterLosingTheTarget(_ change: LostTarget) throws {
        let panel = TrackingPanel()
        let cell = TrackingCell(textCell: "Apply")
        let button = makeButton(in: panel, cell: cell, origin: NSPoint(x: 14, y: 16))
        let host = try AppKitHost(panel)
        defer { host.close() }
        let window = try #require(panel.window)
        let destination = NSView()
        let other = try AppKitHost(destination)
        defer { other.close() }
        let item = try host.byRole(.button, name: "Apply").exactlyOne()
        cell.activation = window.convertToScreen(NSRect(x: 46, y: 28, width: 0, height: 0)).origin
        button.originalRoot = panel
        panel.onHit = {
            switch change {
            case .window: destination.addSubview(button)
            case .cell: button.cell = TrackingCell(textCell: "Apply")
            case .mouse: window.ignoresMouseEvents = true
            }
            button.watchedPoint = NSPoint(x: 46, y: 28)
        }
        defer { panel.onHit = nil }
        expectFailure(.notHittable) { try item.press(requiringCenterHit: true) }
        #expect(button.watchedPoint != nil)
        #expect(!button.convertedFromAnotherWindow && !button.convertedWatchedPoint)
        #expect(cell.points.isEmpty && panel.actions == 0)
        try host.checkIsolation()
        try other.checkIsolation()
    }

    @Test func aFixedScreenFrameCannotMaskWindowMotion() throws {
        let panel = TrackingPanel()
        let cell = TrackingCell(textCell: "Apply")
        let button = makeButton(in: panel, cell: cell, origin: NSPoint(x: 14, y: 16))
        let host = try AppKitHost(panel)
        defer { host.close() }
        let window = try #require(panel.window)
        let item = try host.byRole(.button, name: "Apply").exactlyOne()
        let original = window.frame.origin
        button.fixedFrame = button.accessibilityFrame()
        cell.test = { _ in
            window.setFrameOrigin(NSPoint(x: original.x + 8, y: original.y))
            return true
        }
        defer { cell.test = nil }
        expectFailure(.notHittable) { try item.press(requiringCenterHit: true) }
        #expect(window.frame.origin.x == original.x + 8)
        #expect(cell.points.count == 1 && panel.actions == 0)
        try host.checkIsolation()
    }

    @Test(arguments: [false, true], [false, true])
    func aRestrictedPositionIsNeverRead(onCell: Bool, frame: Bool) throws {
        let panel = TrackingPanel()
        let cell = TrackingCell(textCell: "Apply")
        let button = makeButton(in: panel, cell: cell, origin: NSPoint(x: 14, y: 16))
        let host = try AppKitHost(panel)
        defer { host.close() }
        let item = try host.byRole(.button, name: "Apply").exactlyOne()
        var read = false
        let selector =
            frame
            ? #selector(
                NSAccessibilityProtocol.accessibilityFrame as (any NSAccessibilityProtocol) -> () -> NSRect)
            : #selector(NSAccessibilityProtocol.accessibilityActivationPoint)
        if onCell { cell.denied = selector } else { button.denied = selector }
        if frame {
            button.onRead = { read = true }
        } else {
            button.onActivation = { read = true }
            cell.onActivation = { read = true }
        }
        cell.test = { _ in true }
        expectFailure(.unsupported) { _ = try item.geometry() }
        expectFailure(.unsupported) { try item.press(requiringCenterHit: true) }
        #expect(!read && cell.points.isEmpty)
        #expect(panel.actions == 0)
        try item.press()
        #expect(!read && panel.actions == 1)
        try host.checkIsolation()
    }

    @Test(arguments: [false, true])
    func doNotReadTheCellIfTheControlRevokesPermissionOrChangesItsOwner(
        revoke: Bool
    ) throws {
        let panel = TrackingPanel()
        let cell = TrackingCell(textCell: "Apply")
        let button = makeButton(in: panel, cell: cell, origin: NSPoint(x: 14, y: 16))
        let other = NSButton()
        let host = try AppKitHost(panel)
        defer { host.close() }
        let item = try host.byRole(.button, name: "Apply").exactlyOne()
        var updated = false
        var read = false
        cell.test = { _ in true }
        cell.onActivation = { read = true }
        button.onActivation = {
            updated = true
            if revoke {
                button.denied = #selector(NSAccessibilityProtocol.accessibilityActivationPoint)
            } else {
                cell.controlView = other
            }
        }
        defer {
            button.onActivation = nil
            cell.controlView = button
        }
        expectFailure(revoke ? .unsupported : .notHittable) {
            try item.press(requiringCenterHit: true)
        }
        #expect(updated && !read && cell.points.isEmpty)
        #expect(panel.actions == 0)
        try host.checkIsolation()
    }

    @Test(arguments: [false, true])
    func eachPositionIsCheckedOncePerPassInWindowCoordinates(duplicate: Bool) throws {
        let panel = TrackingPanel()
        let cell = TrackingCell(textCell: "Apply")
        let button = makeButton(in: panel, cell: cell, origin: NSPoint(x: 14, y: 16))
        let host = try AppKitHost(panel)
        defer { host.close() }
        let window = try #require(panel.window)
        window.setFrameOrigin(NSPoint(x: 317, y: 253))
        let center = button.convert(NSPoint(x: 50, y: 12), to: nil)
        let frame = NSPoint(x: center.x + 2, y: center.y + 1)
        let control = NSPoint(x: center.x - 6, y: center.y + 1)
        let indicator = NSPoint(x: center.x + 4, y: center.y - 1)
        func toScreen(_ point: NSPoint) -> NSPoint {
            window.convertToScreen(NSRect(origin: point, size: .zero)).origin
        }
        button.reportedShift = NSPoint(x: 2, y: 1)
        button.activation = toScreen(duplicate ? center : control)
        cell.activation = toScreen(duplicate ? frame : indicator)
        cell.test = { _ in true }
        let item = try host.byRole(.button, name: "Apply").exactlyOne()
        try item.press(requiringCenterHit: true)
        let pass = duplicate ? [center, frame] : [center, frame, control, indicator]
        #expect(cell.points == pass + pass)
        #expect(panel.actions == 1)
        try host.checkIsolation()
    }

    @Test(arguments: [77.5, 79.5, 80.5])
    func anAccessibleFrameCanMoveAClickPastTheCellEdge(width: CGFloat) throws {
        let panel = TrackingPanel()
        let button = TrackingButton(
            checkboxWithTitle: "Pin", target: panel, action: #selector(TrackingPanel.changed))
        // These widths straddle the right edge of a left-to-right cell.
        button.userInterfaceLayoutDirection = .leftToRight
        button.frame = NSRect(x: 14, y: 16, width: width, height: 16)
        button.reportedShift = NSPoint(x: 1, y: 0)
        panel.addSubview(button)
        let host = try AppKitHost(panel)
        defer { host.close() }
        let pin = host.byRole(.checkBox, name: "Pin")
        let window = try #require(button.window)
        try #require(try pin.read().checkState == .off && button.state == .off)
        let visual = button.convert(button.bounds, to: nil)
        let reported = window.convertFromScreen(button.accessibilityFrame())
        let center = NSPoint(x: visual.midX, y: visual.midY)
        let shifted = NSPoint(x: reported.midX, y: reported.midY)
        let rounded = NSPoint(x: shifted.x.rounded(), y: shifted.y)
        try #require(shifted.x == center.x + 1 && shifted.y == center.y)
        try #require(try tracks(button, at: center))
        try #require(try tracks(button, at: NSPoint(x: center.x.rounded(), y: center.y)))
        try #require(try tracks(button, at: shifted) == (width < 80))
        try #require(try tracks(button, at: rounded) == (width < 79))
        let item = try pin.exactlyOne()
        if width < 79 {
            #expect(try item.geometry().isCenterHittable)
            try item.press(requiringCenterHit: true)
            #expect(try pin.read().checkState == .on)
            #expect(panel.actions == 1 && button.state == .on)
        } else {
            #expect(try item.geometry().centerHit == .missed)
            expectFailure(.notHittable) { try item.press(requiringCenterHit: true) }
            #expect(try pin.read().checkState == .off)
            #expect(panel.actions == 0 && button.state == .off)
        }
        try host.checkIsolation()
    }

    @Test(arguments: [1, 2])
    func aChangeToTheReportedFrameDuringCellTrackingStopsThePress(pass: Int) throws {
        let panel = TrackingPanel()
        let cell = TrackingCell(textCell: "Apply")
        let button = makeButton(in: panel, cell: cell, origin: NSPoint(x: 14, y: 16))
        button.reportedShift = NSPoint(x: 2, y: -1)
        let host = try AppKitHost(panel)
        defer { host.close() }
        let item = try host.byRole(.button, name: "Apply").exactlyOne()
        let window = try #require(button.window)
        let reported = window.convertFromScreen(button.accessibilityFrame())
        let shifted = NSPoint(x: reported.midX, y: reported.midY)
        let center = button.convert(NSPoint(x: 50, y: 12), to: nil)
        try #require(shifted == NSPoint(x: center.x + 2, y: center.y - 1))
        cell.test = { point in
            if point == shifted, cellCount(cell.points, at: point) == pass {
                button.reportedShift = NSPoint(x: 2, y: 1)
            }
            return true
        }
        defer { cell.test = nil }
        expectFailure(.notHittable) { try item.press(requiringCenterHit: true) }
        #expect(button.reportedShift == NSPoint(x: 2, y: 1))
        #expect(cellCount(cell.points, at: shifted) == pass)
        #expect(panel.actions == 0)
        try host.checkIsolation()
    }

    @Test(arguments: [0, 1, 2, 3], [1, 2])
    func aShiftedFrameHasItsOwnHalfPointTies(corner: Int, pass: Int) throws {
        let panel = TrackingPanel()
        let cell = TrackingCell(textCell: "Apply")
        let button = makeButton(in: panel, cell: cell, origin: NSPoint(x: 14, y: 16))
        button.reportedShift = NSPoint(x: -1.5, y: 1.5)
        let host = try AppKitHost(panel)
        defer { host.close() }
        let item = try host.byRole(.button, name: "Apply").exactlyOne()
        let center = button.convert(NSPoint(x: 50, y: 12), to: nil)
        let shifted = NSPoint(x: center.x - 1.5, y: center.y + 1.5)
        let blocked = NSPoint(
            x: shifted.x + (corner.isMultiple(of: 2) ? -0.5 : 0.5),
            y: shifted.y + (corner < 2 ? -0.5 : 0.5))
        cell.test = { point in
            point != blocked || cellCount(cell.points, at: point) < pass
        }
        defer { cell.test = nil }
        expectFailure(.notHittable) { try item.press(requiringCenterHit: true) }
        #expect(cellCount(cell.points, at: center) == pass)
        #expect(cellCount(cell.points, at: shifted) == pass)
        #expect(cellCount(cell.points, at: blocked) == pass)
        #expect(cell.points.last == blocked)
        #expect(panel.actions == 0)
        try host.checkIsolation()
    }

    enum FrameChange: CaseIterable { case rename, disable, replaceTarget }

    @Test(arguments: FrameChange.allCases)
    func readingThePositionCannotAuthorizeAChangedControl(_ change: FrameChange) throws {
        let panel = TrackingPanel()
        let other = TrackingPanel()
        let button = TrackingButton(
            checkboxWithTitle: "Pin", target: panel, action: #selector(TrackingPanel.changed))
        button.sizeToFit()
        panel.addSubview(button)
        let host = try AppKitHost(panel)
        let second = try AppKitHost(other)
        defer {
            host.close()
            second.close()
        }
        let item = try host.byRole(.checkBox, name: "Pin").exactlyOne()
        var changed = false
        button.onRead = {
            changed = true
            switch change {
            case .rename: button.title = "Keep"
            case .disable: button.isEnabled = false
            case .replaceTarget: button.target = other
            }
        }
        defer { button.onRead = nil }
        expectFailure(change == .disable ? .disabled : .stale) {
            try item.press(requiringCenterHit: true)
        }
        #expect(changed)
        #expect(button.state == .off && panel.actions == 0 && other.actions == 0)
        try host.checkIsolation()
        try second.checkIsolation()
    }

    @Test(arguments: [false, true])
    func aReportedCenterUnderASiblingBlocksOnlyTheStrictPress(strict: Bool) throws {
        let panel = TrackingPanel()
        let button = TrackingButton(
            checkboxWithTitle: "Pin", target: panel, action: #selector(TrackingPanel.changed))
        button.frame = NSRect(x: 14, y: 16, width: 48, height: 20)
        button.reportedShift = NSPoint(x: 1, y: 0)
        panel.addSubview(button)
        let cover = NSView(frame: NSRect(x: 38.25, y: 16, width: 10, height: 20))
        panel.addSubview(cover)
        let host = try AppKitHost(panel)
        defer { host.close() }
        let item = try host.byRole(.checkBox, name: "Pin").exactlyOne()
        let parent = try #require(panel.superview)
        let center = button.convert(NSPoint(x: 24, y: 10), to: nil)
        let shifted = NSPoint(x: center.x + 1, y: center.y)
        try #require(panel.hitTest(parent.convert(center, from: nil)) === button)
        try #require(panel.hitTest(parent.convert(shifted, from: nil)) === cover)
        try #require(try tracks(button, at: center))
        try #require(try tracks(button, at: shifted))
        if strict {
            #expect(try !item.geometry().isCenterHittable)
            expectFailure(.notHittable) { try item.press(requiringCenterHit: true) }
            #expect(button.state == .off && panel.actions == 0)
        } else {
            try item.press()
            #expect(button.state == .on && panel.actions == 1)
        }
        try host.checkIsolation()
    }

    @Test(arguments: [false, true], [false, true])
    func aReportedActivationPointCanMissWhileTheCenterTracks(onCell: Bool, covered: Bool) throws {
        let panel = TrackingPanel()
        let cell = TrackingCell(textCell: "Apply")
        let button = makeButton(in: panel, cell: cell, origin: NSPoint(x: 14, y: 16))
        let host = try AppKitHost(panel)
        defer { host.close() }
        let window = try #require(panel.window)
        let item = try host.byRole(.button, name: "Apply").exactlyOne()
        let center = button.convert(NSPoint(x: 50, y: 12), to: nil)
        let activation = NSPoint(x: center.x + 2.5, y: center.y + 1)
        let screen = window.convertToScreen(NSRect(origin: activation, size: .zero)).origin
        if onCell {
            cell.activation = screen
        } else {
            button.activation = screen
        }
        let blocked = NSPoint(x: activation.x + 0.5, y: activation.y)
        cell.test = { covered || $0 != blocked }
        defer { cell.test = nil }
        let cover = NSView(frame: NSRect(x: 66, y: 28, width: 2, height: 2))
        if covered { panel.addSubview(cover) }
        let parent = try #require(panel.superview)
        try #require(panel.hitTest(parent.convert(center, from: nil)) === button)
        try #require((panel.hitTest(parent.convert(activation, from: nil)) === button) != covered)
        #expect(try !item.geometry().isCenterHittable)
        if covered {
            #expect(cellCount(cell.points, at: activation) == 0)
            // Probing through an overlay could remove it before the final hit.
            cell.test = { point in
                if point == activation { cover.removeFromSuperview() }
                return true
            }
        }
        expectFailure(.notHittable) { try item.press(requiringCenterHit: true) }
        if covered {
            #expect(cover.superview === panel)
            #expect(cellCount(cell.points, at: activation) == 0)
        }
        #expect(panel.actions == 0)
        try host.checkIsolation()
    }

    @Test(arguments: [false, true])
    func theActivationPointMustRemainStableThroughTheFinalProbe(onCell: Bool) throws {
        let panel = TrackingPanel()
        let cell = TrackingCell(textCell: "Apply")
        let button = makeButton(in: panel, cell: cell, origin: NSPoint(x: 14, y: 16))
        let host = try AppKitHost(panel)
        defer { host.close() }
        let window = try #require(panel.window)
        let item = try host.byRole(.button, name: "Apply").exactlyOne()
        let first = button.convert(NSPoint(x: 52, y: 13), to: nil)
        let second = button.convert(NSPoint(x: 48, y: 12), to: nil)
        func set(_ point: NSPoint) {
            let screen = window.convertToScreen(NSRect(origin: point, size: .zero)).origin
            if onCell {
                cell.activation = screen
            } else {
                button.activation = screen
            }
        }
        set(first)
        cell.test = { point in
            if point == first, cellCount(cell.points, at: first) == 2 {
                set(second)
            }
            return true
        }
        defer { cell.test = nil }
        expectFailure(.notHittable) { try item.press(requiringCenterHit: true) }
        #expect(cellCount(cell.points, at: first) == 2)
        #expect(!cell.points.contains(second))
        #expect(panel.actions == 0)
        try host.checkIsolation()
    }

    enum PositionSource: CaseIterable { case frame, buttonPoint, cellPoint }

    @Test(arguments: PositionSource.allCases, [false, true])
    func aPositionGetterCannotSendAnotherProbeToAnOldReceiver(
        _ source: PositionSource, changeWindow: Bool
    ) throws {
        let panel = TrackingPanel()
        let cell = TrackingCell(textCell: "Apply")
        let button = makeButton(in: panel, cell: cell, origin: NSPoint(x: 14, y: 16))
        let replacement = TrackingCell(textCell: "Apply")
        let host = try AppKitHost(panel)
        defer { host.close() }
        let other = TrackingPanel()
        let second = try AppKitHost(other)
        defer { second.close() }
        let item = try host.byRole(.button, name: "Apply").exactlyOne()
        cell.test = { _ in true }
        replacement.test = { _ in true }
        button.originalRoot = panel
        var changed = false
        var unexpectedRead = false
        let interrupt = {
            changed = true
            if changeWindow {
                other.addSubview(button)
            } else {
                button.cell = replacement
            }
        }
        switch source {
        case .frame:
            button.onRead = interrupt
            button.onActivation = { unexpectedRead = true }
        case .buttonPoint:
            button.onActivation = interrupt
            cell.onActivation = { unexpectedRead = true }
        case .cellPoint:
            cell.onActivation = interrupt
        }
        defer {
            button.onRead = nil
            button.onActivation = nil
            cell.onActivation = nil
        }
        expectFailure(.notHittable) { try item.press(requiringCenterHit: true) }
        #expect(changed && !unexpectedRead)
        #expect(!button.convertedFromAnotherWindow)
        #expect(cell.points.isEmpty && replacement.points.isEmpty)
        #expect(panel.actions == 0 && other.actions == 0)
        try host.checkIsolation()
        try second.checkIsolation()
    }

    @Test(arguments: PositionSource.allCases)
    func aNonfinitePositionCannotAuthorizeTracking(_ source: PositionSource) throws {
        let panel = TrackingPanel()
        let cell = TrackingCell(textCell: "Apply")
        let button = makeButton(in: panel, cell: cell, origin: NSPoint(x: 14, y: 16))
        let host = try AppKitHost(panel)
        defer { host.close() }
        let item = try host.byRole(.button, name: "Apply").exactlyOne()
        let invalid = NSPoint(x: CGFloat.infinity, y: 30)
        cell.test = { _ in true }
        switch source {
        case .frame: button.reportedShift = invalid
        case .buttonPoint: button.activation = invalid
        case .cellPoint: cell.activation = invalid
        }
        #expect(try item.geometry().centerHit == .missed)
        expectFailure(.notHittable) { try item.press(requiringCenterHit: true) }
        #expect(panel.actions == 0 && cell.points.isEmpty)
        try host.checkIsolation()
    }
}
