import AppKit
import AppKitTesting
import Testing

@MainActor
struct MouseValidationTests {
    enum ChangeDuringGestureCheck: CaseIterable { case detach, reparent, disable, hide, addGesture }

    enum Reuse: CaseIterable { case buttonName, rowName, duplicate }

    @Test(arguments: Reuse.allCases, [false, true])
    func aGestureGetterCannotConcealOrIntroduceReuseOfThePressedButton(
        _ change: Reuse, duringInspection: Bool
    ) throws {
        let root = NSView()
        let row = NSView(frame: NSRect(x: 0, y: 0, width: 320, height: 130))
        row.setAccessibilityElement(true)
        row.setAccessibilityRole(.group)
        row.setAccessibilityLabel("Draft")
        root.addSubview(row)
        let button = MouseButton(frame: NSRect(x: 20, y: 20, width: 120, height: 40))
        let duplicate = MouseButton(frame: NSRect(x: 175, y: 20, width: 120, height: 40))
        row.addSubview(button)
        let host = try AppKitHost(root)
        defer { host.close() }
        let draft = try host.byRole(.group, name: "Draft").exactlyOne()
        let clear = try host.byRole(.button, name: "Clear", within: draft).exactlyOne()
        func reuse(_ changed: Bool) {
            switch change {
            case .buttonName: button.setAccessibilityLabel(changed ? "Publish" : "Clear")
            case .rowName: row.setAccessibilityLabel(changed ? "Published" : "Draft")
            case .duplicate:
                if changed { row.addSubview(duplicate) } else { duplicate.removeFromSuperview() }
            }
        }
        var inspected = false
        button.didReceive = { phase in
            guard phase == .leftMouseDown else { return }
            if !duringInspection { reuse(true) }
            button.onGestureRead = {
                inspected = true
                reuse(duringInspection)
            }
        }
        defer {
            button.didReceive = nil
            button.onGestureRead = nil
        }
        expectFailure(change == .duplicate ? .ambiguous : .stale) {
            try clear.sendMouseSequence(draggingThrough: [NSPoint(x: 84, y: 40)])
        }
        #expect(inspected == duringInspection)
        #expect(button.events.map(\.type) == [.leftMouseDown])
        #expect(duplicate.events.isEmpty && button.actions == 0)
        try host.checkIsolation()
    }

    @Test func gestureInspectionMustNotContinueIntoAForeignAncestor() throws {
        let root = NSView()
        let other = MouseButton()
        let view = MouseButton(frame: NSRect(x: 20, y: 20, width: 120, height: 40))
        root.addSubview(view)
        let host = try AppKitHost(root)
        let second = try AppKitHost(other)
        defer {
            host.close()
            second.close()
        }
        let item = try host.byRole(.button).exactlyOne()
        var inspected = false
        view.onGestureRead = { [weak other, weak view] in
            guard let other, let view else { return }
            other.addSubview(view)
            other.onGestureRead = { inspected = true }
        }
        expectFailure(.stale) { try item.sendMouseSequence() }
        #expect(view.window === other.window && !inspected)
        #expect(view.events.isEmpty && other.events.isEmpty)
        other.onGestureRead = nil
        try host.checkIsolation()
        try second.checkIsolation()
    }

    @Test func aHitCanScheduleDisablementOnTheFinalGestureCheck() throws {
        let root = NSView()
        let view = MouseButton(frame: NSRect(x: 20, y: 20, width: 120, height: 40))
        root.addSubview(view)
        let host = try AppKitHost(root)
        defer { host.close() }
        let button = try host.byRole(.button).exactlyOne()
        view.onHit = { [weak view] in
            view?.onGestureRead = { [weak view] in view?.setAccessibilityEnabled(false) }
        }
        expectFailure(.disabled) { try button.sendMouseSequence() }
        #expect(!view.isAccessibilityEnabled())
        #expect(view.events.isEmpty)
        try host.checkIsolation()
    }

    @Test(arguments: [false, true])
    func doNotInspectGesturesAfterAnEventMovesTheButtonElsewhere(foreign: Bool) throws {
        let root = NSView()
        let other = NSView()
        let view = MouseButton(frame: NSRect(x: 20, y: 20, width: 120, height: 40))
        root.addSubview(view)
        let host = try AppKitHost(root)
        let second = try AppKitHost(other)
        defer {
            host.close()
            second.close()
        }
        let button = try host.byRole(.button).exactlyOne()
        var extraInspection = false
        view.didReceive = { [weak view, weak other] phase in
            guard let view, phase == .leftMouseDown else { return }
            if foreign { other?.addSubview(view) } else { view.setAccessibilityEnabled(false) }
            view.onGestureRead = { extraInspection = true }
        }
        expectFailure(foreign ? .stale : .disabled) { try button.sendMouseSequence() }
        #expect(!extraInspection)
        #expect(view.events.map(\.type) == [.leftMouseDown])
        #expect(view.actions == 0)
        view.onGestureRead = nil
        try host.checkIsolation()
        try second.checkIsolation()
    }

    enum NextEvent: CaseIterable {
        case down, up, secondDown, secondUp, drag

        var prior: [NSEvent.EventType] {
            switch self {
            case .down: []
            case .up, .drag: [.leftMouseDown]
            case .secondDown: [.leftMouseDown, .leftMouseUp]
            case .secondUp: [.leftMouseDown, .leftMouseUp, .leftMouseDown]
            }
        }
    }

    @Test(arguments: ChangeDuringGestureCheck.allCases, NextEvent.allCases)
    func gestureInspectionCannotRetargetAnEvent(
        _ change: ChangeDuringGestureCheck, next: NextEvent
    ) throws {
        let delivered = next.prior.count
        let root = NSView()
        let row = NSView(frame: NSRect(x: 0, y: 0, width: 300, height: 120))
        row.setAccessibilityElement(true)
        row.setAccessibilityRole(.group)
        row.setAccessibilityLabel("Draft")
        root.addSubview(row)
        let view = MouseButton(frame: NSRect(x: 20, y: 20, width: 120, height: 40))
        row.addSubview(view)
        let host = try AppKitHost(root)
        defer { host.close() }
        let draft = try host.byRole(.group, name: "Draft").exactlyOne()
        let button = try host.byRole(.button, within: draft).exactlyOne()
        var inspected = false
        func arrangeChange() {
            view.onGestureRead = { [weak root, weak view] in
                guard let view else { return }
                inspected = true
                switch change {
                case .detach: view.removeFromSuperview()
                case .reparent: root?.addSubview(view)
                case .disable: view.setAccessibilityEnabled(false)
                case .hide: view.isHidden = true
                case .addGesture: view.addGestureRecognizer(NSClickGestureRecognizer())
                }
            }
        }
        if delivered == 0 { arrangeChange() }
        view.didReceive = { [weak view] _ in
            if view?.events.count == delivered { arrangeChange() }
        }
        defer { view.didReceive = nil }
        let reason: AppKitTestError.Reason =
            switch change {
            case .disable: .disabled
            case .addGesture: .unsupported
            default: .stale
            }
        expectFailure(reason) {
            if next == .drag {
                try button.sendMouseSequence(draggingThrough: [NSPoint(x: 110, y: 42)])
            } else {
                try button.sendDoubleClick()
            }
        }
        #expect(inspected)
        #expect(view.events.map(\.type) == next.prior)
        #expect(view.actions == delivered / 2)
        #expect(view.doubleActions == 0)
        try host.checkIsolation()
    }

    @Test(arguments: [false, true])
    func aGestureGetterCanCoverTheFirstOrSecondClick(second: Bool) throws {
        let root = NSView()
        let view = MouseButton(frame: NSRect(x: 20, y: 20, width: 120, height: 40))
        root.addSubview(view)
        let host = try AppKitHost(root)
        defer { host.close() }
        let button = try host.byRole(.button).exactlyOne()
        let cover = NSView(frame: view.frame)
        let install = { [weak root] in root?.addSubview(cover) }
        if second {
            view.didReceive = { [weak view] phase in
                if phase == .leftMouseUp { view?.onGestureRead = { install() } }
            }
        } else {
            view.onGestureRead = { install() }
        }
        expectFailure(.notHittable) { try button.sendDoubleClick() }
        #expect(cover.superview === root)
        #expect(view.events.map(\.clickCount) == (second ? [1, 1] : []))
        #expect(view.actions == (second ? 1 : 0))
        try host.checkIsolation()
    }
}

extension MouseValidationTests {
    enum ChangeAfterHit: CaseIterable {
        case button, row, duplicate, cover, deferredCover, recognizer

        var failure: AppKitTestError.Reason {
            switch self {
            case .button, .row: .stale
            case .duplicate: .ambiguous
            case .cover, .deferredCover: .notHittable
            case .recognizer: .unsupported
            }
        }
    }

    @Test(arguments: ChangeAfterHit.allCases, [false, true])
    func aHitCanScheduleReuseOrOcclusionDuringGestureInspection(
        _ change: ChangeAfterHit, secondClick: Bool
    ) throws {
        let root = NSView()
        let row = ReusedRow(frame: NSRect(x: 0, y: 0, width: 320, height: 130))
        row.setAccessibilityElement(true)
        row.setAccessibilityRole(.group)
        row.setAccessibilityLabel("Draft")
        root.addSubview(row)
        let view = MouseButton(frame: NSRect(x: 20, y: 20, width: 120, height: 40))
        row.addSubview(view)
        let host = try AppKitHost(root)
        defer { host.close() }
        let draft = try host.byRole(.group, name: "Draft").exactlyOne()
        let button = try host.byRole(.button, name: "Clear", within: draft).exactlyOne()
        var changed = false
        func arm() {
            view.onHit = {
                view.onGestureRead = {
                    changed = true
                    switch change {
                    case .button: view.setAccessibilityLabel("Publish")
                    case .row: row.setAccessibilityLabel("Published")
                    case .duplicate:
                        row.addSubview(MouseButton(frame: NSRect(x: 175, y: 20, width: 120, height: 40)))
                    case .cover: row.addSubview(NSView(frame: view.frame))
                    case .deferredCover:
                        row.coverOnLayout = NSView(frame: view.frame)
                        row.needsLayout = true
                    case .recognizer: view.addGestureRecognizer(NSClickGestureRecognizer())
                    }
                }
            }
        }
        if secondClick {
            view.didReceive = { event in
                if event == .leftMouseUp && view.actions == 1 { arm() }
            }
        } else {
            arm()
        }
        defer {
            view.onHit = nil
            view.onGestureRead = nil
            view.didReceive = nil
        }
        expectFailure(change.failure) { try button.sendDoubleClick() }
        #expect(changed)
        #expect(view.events.map(\.type) == (secondClick ? [.leftMouseDown, .leftMouseUp] : []))
        #expect(view.actions == (secondClick ? 1 : 0))
        #expect(view.doubleActions == 0 && view.presses == 0)
        try host.checkIsolation()
    }
}

private final class ReusedRow: NSView {
    var coverOnLayout: NSView?

    override func layout() {
        super.layout()
        if let cover = coverOnLayout {
            coverOnLayout = nil
            addSubview(cover)
        }
    }
}

extension MouseValidationTests {
    enum LayoutChange: CaseIterable { case shrink, scroll, scale }
    enum Before: CaseIterable { case down, drag, release }

    @Test(arguments: LayoutChange.allCases, Before.allCases)
    func aDragStopsWhenTheNextPointLeavesTheHostOrChangesWindowCoordinates(
        _ change: LayoutChange, before: Before
    ) throws {
        let root = NSView()
        let button = MouseButton(frame: NSRect(x: 20, y: 20, width: 100, height: 40))
        root.addSubview(button)
        let host = try AppKitHost(root, size: NSSize(width: 360, height: 220))
        defer { host.close() }
        let item = try host.byRole(.button).exactlyOne()
        var changed = false
        func update() {
            changed = true
            switch change {
            case .shrink: root.window?.setContentSize(NSSize(width: 180, height: 220))
            case .scroll: root.setBoundsOrigin(NSPoint(x: 12, y: 0))
            case .scale: root.setBoundsSize(NSSize(width: 320, height: 220))
            }
        }
        if before == .down {
            button.onHit = update
        } else {
            button.didReceive = { event in
                if (before == .drag && event == .leftMouseDown)
                    || (before == .release && event == .leftMouseDragged)
                {
                    update()
                }
            }
        }
        defer {
            button.onHit = nil
            button.didReceive = nil
        }
        // Scrolling or scaling during hit testing moves the center itself.
        let movedCenter = before == .down && change != .shrink
        expectFailure(movedCenter ? .notHittable : .stale) {
            try item.sendMouseSequence(draggingThrough: [NSPoint(x: 264, y: 56)])
        }
        #expect(changed)
        let expected: [NSEvent.EventType] =
            switch before {
            case .down: []
            case .drag: [.leftMouseDown]
            case .release: [.leftMouseDown, .leftMouseDragged]
            }
        #expect(button.events.map(\.type) == expected)
        #expect(button.actions == 0)
        try host.checkIsolation()
    }
}

extension MouseValidationTests {
    @Test func movingTheReceiverDoesNotRetargetTheDragOrTheWindowPoint() throws {
        let root = NSView()
        let button = MouseButton(frame: NSRect(x: 20, y: 20, width: 100, height: 40))
        root.addSubview(button)
        let host = try AppKitHost(root, size: NSSize(width: 360, height: 220))
        defer { host.close() }
        let item = try host.byRole(.button).exactlyOne()
        let point = NSPoint(x: 264, y: 56)
        button.didReceive = { [weak button, weak root] event in
            if event == .leftMouseDown {
                root?.window?.setContentSize(NSSize(width: 500, height: 220))
                button?.setFrameOrigin(NSPoint(x: 210, y: 30))
            }
        }
        try item.sendMouseSequence(draggingThrough: [point])
        #expect(button.events.map(\.type) == [.leftMouseDown, .leftMouseDragged, .leftMouseUp])
        #expect(button.events.suffix(2).allSatisfy { root.convert($0.locationInWindow, from: nil) == point })
        #expect(button.actions == 1)
        try host.checkIsolation()
    }
}

extension MouseValidationTests {
    enum OptOut: CaseIterable { case duringGestureCheck, onDown, onDrag }

    @Test(arguments: OptOut.allCases)
    func aWindowCanStopAcceptingMouseInputDuringADrag(_ phase: OptOut) throws {
        let view = MouseButton()
        let host = try AppKitHost(view)
        defer { host.close() }
        let window = try #require(view.window)
        let clear = try host.byRole(.button, name: "Clear").exactlyOne()
        if phase == .duringGestureCheck {
            view.onHit = { [weak view] in
                view?.onGestureRead = { window.ignoresMouseEvents = true }
            }
        } else {
            view.didReceive = { event in
                if event == (phase == .onDown ? .leftMouseDown : .leftMouseDragged) {
                    window.ignoresMouseEvents = true
                }
            }
        }
        defer {
            view.onHit = nil
            view.onGestureRead = nil
            view.didReceive = nil
        }
        expectFailure(.notHittable) {
            try clear.sendMouseSequence(draggingThrough: [NSPoint(x: 92, y: 76)])
        }
        let expected: [NSEvent.EventType] =
            switch phase {
            case .duringGestureCheck: []
            case .onDown: [.leftMouseDown]
            case .onDrag: [.leftMouseDown, .leftMouseDragged]
            }
        #expect(view.events.map(\.type) == expected)
        #expect(window.ignoresMouseEvents && view.actions == 0)
        try host.checkIsolation()
    }
}
