import AppKit
import AppKitTesting
import Testing

@MainActor
struct CenterValidationTests {
    enum Change: CaseIterable { case layout, sibling }
    enum Operation: CaseIterable { case geometry, press, focus, click, doubleClick, secondClick }

    @Test func anInterceptedHitIsNeverTriedAgainEvenIfTheCoverDisappears() throws {
        let panel = Panel()
        let box = NSButton(checkboxWithTitle: "Share", target: panel, action: #selector(Panel.toggle))
        box.sizeToFit()
        panel.addSubview(box)
        let cover = NSView(frame: box.frame)
        panel.addSubview(cover)
        let host = try AppKitHost(panel)
        defer { host.close() }
        let share = try host.byRole(.checkBox, name: "Share").exactlyOne()
        panel.hits.removeAll(keepingCapacity: true)
        let pass = try panel.unobstructedPass(for: box)
        panel.onHit = { cover.isHidden = true }
        expectFailure(.notHittable) { try share.press(requiringCenterHit: true) }
        #expect(panel.hits == [pass[0]] && cover.isHidden)
        #expect(panel.commits == 0 && box.state == .off)
        #expect(try share.geometry().isCenterHittable)
        #expect(panel.hits == [pass[0]] + pass + pass)
        try host.checkIsolation()
    }

    @Test(arguments: Change.allCases, [1, 2])
    func aViewCoveredByTheLastCellProbeCannotActivate(_ change: Change, probe: Int) throws {
        let panel = Panel()
        let box = TrackingButton(frame: NSRect(x: 14, y: 16, width: 120, height: 34))
        let cell = TrackingCell(textCell: "Apply")
        box.cell = cell
        box.reportedShift = .zero
        box.activation = .zero
        cell.activation = .zero
        box.target = panel
        box.action = #selector(Panel.toggle)
        let cover = NSView(frame: box.frame)
        cover.isHidden = true
        let status = Status(frame: NSRect(x: 20, y: 100, width: 160, height: 24))
        for item in [box, cover, status] { panel.addSubview(item) }
        let host = try AppKitHost(panel)
        defer {
            cell.test = nil
            host.close()
        }
        let apply = try host.byRole(.button, name: "Apply").exactlyOne()
        cell.test = { _ in
            if cell.points.count == probe {
                switch change {
                case .layout:
                    panel.nextLayout = { cover.isHidden = false }
                    panel.needsLayout = true
                case .sibling:
                    status.onRead = { cover.isHidden = false }
                }
            }
            return true
        }
        expectFailure(.notHittable) { try apply.press(requiringCenterHit: true) }
        #expect(cell.points.count == probe)
        #expect(!cover.isHidden && panel.commits == 0)
        #expect(try apply.geometry().centerHit == .missed)
        try host.checkIsolation()
    }

    enum FinalHit: CaseIterable { case rename, duplicate, disable, changeTarget }

    @Test(arguments: FinalHit.allCases)
    func theLastViewHitCannotAuthorizeADifferentPress(_ change: FinalHit) throws {
        let panel = Panel()
        let other = Panel()
        let box = TrackingButton(frame: NSRect(x: 14, y: 16, width: 120, height: 34))
        let cell = TrackingCell(textCell: "Apply")
        box.cell = cell
        box.reportedShift = .zero
        box.activation = .zero
        cell.activation = .zero
        box.target = panel
        box.action = #selector(Panel.toggle)
        panel.addSubview(box)
        let host = try AppKitHost(panel)
        defer {
            cell.test = nil
            panel.onHit = nil
            host.close()
        }
        let apply = try host.byRole(.button, name: "Apply").exactlyOne()
        var changed = false
        cell.test = { _ in
            if cell.points.count == 2 {
                panel.onHit = {
                    changed = true
                    switch change {
                    case .rename:
                        box.title = "Remove"
                    case .duplicate:
                        let extra = NSButton(title: "Apply", target: nil, action: nil)
                        extra.frame = NSRect(x: 200, y: 16, width: 120, height: 34)
                        panel.addSubview(extra)
                    case .disable:
                        box.isEnabled = false
                    case .changeTarget:
                        box.target = other
                    }
                }
            }
            return true
        }
        let reason: AppKitTestError.Reason =
            switch change {
            case .duplicate: .ambiguous
            case .disable: .disabled
            case .rename, .changeTarget: .stale
            }
        expectFailure(reason) { try apply.press(requiringCenterHit: true) }
        #expect(changed)
        #expect(panel.commits == 0 && other.commits == 0)
        try host.checkIsolation()
    }

    @Test func pendingLayoutCannotMoveAPressToAnotherHittablePosition() throws {
        let panel = Panel()
        let box = NSButton(checkboxWithTitle: "Share", target: panel, action: #selector(Panel.toggle))
        box.sizeToFit()
        panel.addSubview(box)
        let host = try AppKitHost(panel)
        defer { host.close() }
        let share = try host.byRole(.checkBox, name: "Share").exactlyOne()
        let origin = NSPoint(x: 120, y: 90)
        panel.onHit = { [unowned panel] in
            panel.nextLayout = { box.setFrameOrigin(origin) }
            panel.needsLayout = true
        }
        expectFailure(.notHittable) { try share.press(requiringCenterHit: true) }
        #expect(box.frame.origin == origin)
        #expect(panel.commits == 0 && box.state == .off)
        #expect(try share.geometry().isCenterHittable)
        try host.checkIsolation()
    }

    @Test(arguments: Change.allCases, Operation.allCases)
    func revalidationCannotCoverTheCenterAndStillAllowDelivery(
        _ change: Change, operation: Operation
    ) throws {
        let panel = Panel()
        let box = NSButton(checkboxWithTitle: "Share", target: panel, action: #selector(Panel.toggle))
        box.sizeToFit()
        let field = NSTextField()
        field.setAccessibilityLabel("Title")
        let custom = CenterHitButton()
        custom.setAccessibilityElement(true)
        custom.setAccessibilityRole(.button)
        custom.setAccessibilityLabel("Open")
        custom.setAccessibilityEnabled(true)

        let view: NSView
        switch operation {
        case .geometry, .press: view = box
        case .focus: view = field
        default: view = custom
        }
        if view !== box { view.frame.size = NSSize(width: 180, height: 28) }
        view.frame.origin = NSPoint(x: 20, y: 40)
        let status = Status(frame: NSRect(x: 20, y: 100, width: 150, height: 28))
        let cover = NSView(frame: view.frame)
        cover.isHidden = true
        panel.addSubview(view)
        panel.addSubview(status)
        panel.addSubview(cover)
        let host = try AppKitHost(panel)
        defer { host.close() }

        let item: Element
        switch operation {
        case .geometry, .press: item = try host.byRole(.checkBox, name: "Share").exactlyOne()
        case .focus: item = try host.byRole(.textField, name: "Title").exactlyOne()
        default: item = try host.byRole(.button, name: "Open").exactlyOne()
        }
        try #require(try item.geometry().isCenterHittable)

        // Both immediate hits can succeed. AppKit applies the pending layout
        // or reads the neighboring status during the next tree inspection.
        func scheduleCover() {
            panel.onHit = { [unowned panel] in
                switch change {
                case .layout:
                    panel.nextLayout = { cover.isHidden = false }
                    panel.needsLayout = true
                case .sibling:
                    status.onRead = { cover.isHidden = false }
                }
            }
        }
        if operation == .secondClick {
            custom.onRelease = { scheduleCover() }
        } else {
            scheduleCover()
        }
        defer {
            panel.onHit = nil
            custom.onRelease = nil
        }
        expectFailure(.notHittable) {
            switch operation {
            case .geometry: _ = try item.geometry()
            case .press: try item.press(requiringCenterHit: true)
            case .focus: try item.focusForEditing(requiringCenterHit: true)
            case .click: try item.sendMouseSequence()
            case .doubleClick, .secondClick: try item.sendDoubleClick()
            }
        }
        #expect(!cover.isHidden)
        #expect(panel.commits == 0 && box.state == .off)
        #expect(field.currentEditor() == nil)
        #expect(custom.counts == (operation == .secondClick ? [1, 1] : []))
        #expect(try item.geometry().centerHit == .missed)
        try host.checkIsolation()
    }
}

private final class Panel: NSView {
    var onHit: (() -> Void)?
    var nextLayout: (() -> Void)?
    var commits = 0
    var hits: [NSPoint] = []

    /// Use a half-point interval around each distinct location to build
    /// the expected complete hit list for this unobstructed checkbox.
    func unobstructedPass(for box: NSButton) throws -> [NSPoint] {
        let window = try #require(box.window)
        let cell = try #require(box.cell)
        let frame = box.convert(box.bounds, to: nil)
        let accessible = window.convertFromScreen(box.accessibilityFrame())
        let center = NSPoint(x: frame.midX, y: frame.midY)
        let reported = NSPoint(x: accessible.midX, y: accessible.midY)
        var locations = [center]
        if reported != center { locations.append(reported) }
        try #require(box.accessibilityActivationPoint() == .zero)
        let indicator = cell.accessibilityActivationPoint()
        let point = window.convertFromScreen(NSRect(origin: indicator, size: .zero)).origin
        if indicator != .zero, frame.contains(point), !locations.contains(point) {
            locations.append(point)
        }
        var expected = [NSPoint]()
        for location in locations {
            expected.append(location)
            for x in Int(ceil(location.x - 0.5))...Int(floor(location.x + 0.5)) {
                for y in Int(ceil(location.y - 0.5))...Int(floor(location.y + 0.5)) {
                    let whole = NSPoint(x: x, y: y)
                    if whole != location { expected.append(whole) }
                }
            }
        }
        // Confirm each original location after all cell tracking callbacks.
        return expected + locations
    }

    @objc func toggle(_ sender: NSButton) { commits += 1 }

    override func hitTest(_ point: NSPoint) -> NSView? {
        let result = super.hitTest(point)
        hits.append(superview?.convert(point, to: nil) ?? point)
        let update = onHit
        onHit = nil
        update?()
        return result
    }

    override func layout() {
        super.layout()
        let update = nextLayout
        nextLayout = nil
        update?()
    }
}

extension CenterValidationTests {
    @Test func measurePressesAcrossFormSizes() async throws {
        let extended = ProcessInfo.processInfo.environment["APPKIT_TESTING_MEASURE"] == "1"
        for count in (extended ? [40, 160, 640] : [40]) {
            let panel = Panel()
            for index in 0..<count {
                let label = NSTextField(labelWithString: "Field \(index)")
                label.frame = NSRect(
                    x: 8 + 128 * (index % 8), y: 52 + 20 * (index / 8), width: 120, height: 18)
                panel.addSubview(label)
            }
            let box = NSButton(checkboxWithTitle: "Share", target: panel, action: #selector(Panel.toggle))
            box.sizeToFit()
            box.frame.origin = NSPoint(x: 10, y: 12)
            panel.addSubview(box)
            let size = NSSize(width: 1040, height: 60 + 20 * (count / 8))
            let host = try AppKitHost(panel, size: size)
            defer { host.close() }
            try #require(try host.byRole(.staticText).oneOrMore().count == count)
            let share = host.byRole(.checkBox, name: "Share")
            let retained = try share.exactlyOne()
            try #require(try retained.geometry().isCenterHittable)
            let pass = try panel.unobstructedPass(for: box)
            var times: [Bool: [Duration]] = [:]
            for round in 0...(extended ? 21 : 2) {
                for strict in [round.isMultiple(of: 2), !round.isMultiple(of: 2)] {
                    panel.hits.removeAll(keepingCapacity: true)
                    let expected = panel.commits + 1
                    let start = ContinuousClock.now
                    try retained.press(requiringCenterHit: strict)
                    let elapsed = start.duration(to: .now)
                    if round > 0 { times[strict, default: []].append(elapsed) }
                    try #require(panel.commits == expected)
                    try #require(panel.hits == (strict ? pass + pass : []))
                    let checked = !expected.isMultiple(of: 2)
                    try #require(box.state == (checked ? .on : .off))
                    try #require(try share.read().checkState == (checked ? .on : .off))
                    try host.checkIsolation()
                    await Task.yield()
                }
            }
            if extended {
                for strict in [false, true] {
                    let sorted = try #require(times[strict]?.sorted())
                    try #require(sorted.count == 21)
                    func ms(_ duration: Duration) -> String {
                        let parts = duration.components
                        return String(
                            format: "%.3f", Double(parts.seconds) * 1000 + Double(parts.attoseconds) / 1e15)
                    }
                    print(
                        "MEASURE  \(count) labels, center check \(strict), 21 warm presses, "
                            + "median \(ms(sorted[10])) ms, p95 \(ms(sorted[19])) ms"
                    )
                }
            }
        }
    }
}

private final class Status: NSView {
    var onRead: (() -> Void)?
    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .staticText }
    override func accessibilityLabel() -> String? {
        let update = onRead
        onRead = nil
        update?()
        return "Status"
    }
}

private final class CenterHitButton: NSView, LocalMouseEventTarget {
    var counts: [Int] = []
    var onRelease: (() -> Void)?
    override func mouseDown(with event: NSEvent) { counts.append(event.clickCount) }
    override func mouseUp(with event: NSEvent) {
        counts.append(event.clickCount)
        let update = onRelease
        onRelease = nil
        update?()
    }
}

extension CenterValidationTests {
    enum MousePolicyChange: CaseIterable { case beforeInput, firstHit, confirmation }

    @Test(arguments: MousePolicyChange.allCases)
    func aWindowIgnoringMouseEventsMustBlockAStrictPress(_ change: MousePolicyChange) throws {
        let panel = Panel()
        let box = NSButton(checkboxWithTitle: "Share", target: panel, action: #selector(Panel.toggle))
        box.sizeToFit()
        panel.addSubview(box)
        let host = try AppKitHost(panel)
        defer { host.close() }
        let window = try #require(panel.window)
        let share = try host.byRole(.checkBox, name: "Share").exactlyOne()
        try #require(try share.geometry().isCenterHittable)
        panel.hits.removeAll(keepingCapacity: true)
        let pass = try panel.unobstructedPass(for: box)
        let ignoreMouse = { window.ignoresMouseEvents = true }
        switch change {
        case .beforeInput: ignoreMouse()
        case .firstHit: panel.onHit = ignoreMouse
        case .confirmation:
            func waitForSecondCenter() {
                if panel.hits.count == pass.count + 1 {
                    ignoreMouse()
                } else {
                    panel.onHit = waitForSecondCenter
                }
            }
            panel.onHit = waitForSecondCenter
        }
        defer { panel.onHit = nil }
        expectFailure(.notHittable) { try share.press(requiringCenterHit: true) }
        #expect(window.ignoresMouseEvents)
        switch change {
        case .beforeInput: #expect(panel.hits.isEmpty)
        case .firstHit: #expect(panel.hits == [pass[0]])
        case .confirmation: #expect(panel.hits == pass + [pass[0]])
        }
        #expect(panel.commits == 0 && box.state == .off)
        #expect(try share.geometry().centerHit == .missed)
        try host.checkIsolation()
    }

    @Test func mousePolicyDoesNotDisableSemanticOrKeyboardOperations() throws {
        let panel = Panel()
        let field = NSTextField(frame: NSRect(x: 20, y: 90, width: 160, height: 24))
        field.setAccessibilityLabel("Title")
        field.stringValue = "Draft"
        panel.addSubview(field)
        let box = NSButton(checkboxWithTitle: "Share", target: panel, action: #selector(Panel.toggle))
        box.sizeToFit()
        panel.addSubview(box)
        let host = try AppKitHost(panel)
        defer { host.close() }
        let title = try host.byRole(.textField, name: "Title").exactlyOne()
        let share = try host.byRole(.checkBox, name: "Share").exactlyOne()
        let window = try #require(panel.window)
        window.ignoresMouseEvents = true
        expectFailure(.notHittable) { try title.focusForEditing(requiringCenterHit: true) }
        #expect(try !title.hasFocusNow())
        try share.press()
        #expect(panel.commits == 1 && box.state == .on)
        try title.focusForEditing()
        let editor = try #require(field.currentEditor())
        let before = editor.selectedRange
        expectFailure(.notHittable) { try title.placeCaretAtCenter() }
        #expect(editor.selectedRange == before)
        try title.selectAllText()
        try host.typePrintableASCII("New")
        #expect(editor.string == "New")
        #expect(window.ignoresMouseEvents && window.firstResponder === editor)
        try host.checkIsolation()
    }

    @Test(arguments: [false, true])
    func changingMousePolicyStopsTheRemainingEvents(afterUp: Bool) throws {
        let view = CenterHitButton()
        view.setAccessibilityElement(true)
        view.setAccessibilityRole(.button)
        view.setAccessibilityLabel("Open")
        view.setAccessibilityEnabled(true)
        let host = try AppKitHost(view)
        defer { host.close() }
        let window = try #require(view.window)
        let open = try host.byRole(.button, name: "Open").exactlyOne()
        if afterUp {
            view.onRelease = { window.ignoresMouseEvents = true }
        } else {
            window.ignoresMouseEvents = true
        }
        defer { view.onRelease = nil }
        expectFailure(.notHittable) { try open.sendDoubleClick() }
        #expect(view.counts == (afterUp ? [1, 1] : []))
        #expect(window.ignoresMouseEvents)
        try host.checkIsolation()
    }
}
