import AppKit
import AppKitTesting
import Testing

@MainActor
struct MouseTests {
    @Test func anEmptyDragPathCannotTurnIntoAClick() throws {
        let button = MouseButton()
        let host = try AppKitHost(button)
        defer { host.close() }
        let item = try host.byRole(.button).exactlyOne()
        expectFailure(.unsupported) { try item.sendMouse(.drag(through: [])) }
        #expect(button.events.isEmpty)
        #expect(button.actions == 0)
        try item.sendMouse(.click)
        #expect(button.events.map(\.type) == [.leftMouseDown, .leftMouseUp])
        #expect(button.actions == 1)
    }

    @Test func mouseHandlersAndAccessibilityCanDisagreeOnTheSameButton() throws {
        let view = MouseButton()
        view.ignoreRelease = true
        let host = try AppKitHost(view)
        defer { host.close() }
        let item = try host.byRole(.button, name: "Clear").exactlyOne()
        try item.sendMouse(.click)
        #expect(view.events.map(\.type) == [.leftMouseDown, .leftMouseUp])
        #expect(view.presses == 0)
        #expect(view.actions == 0)
        try item.performAccessibilityPress()
        #expect(view.presses == 1)
        #expect(view.actions == 1)
        #expect(view.events.count == 2)
        try host.checkIsolation()
    }

    @Test func dragOutKeepsTheMouseDownReceiverAndCoordinatesInAFlippedContainer() throws {
        let root = NSView()
        let group = FlippedGroup(frame: NSRect(x: 20, y: 90, width: 360, height: 160))
        root.addSubview(group)
        let first = MouseButton(frame: NSRect(x: 10, y: 20, width: 120, height: 40))
        let other = MouseButton(frame: NSRect(x: 190, y: 20, width: 120, height: 40))
        other.setAccessibilityLabel("Decoy")
        group.addSubview(first)
        group.addSubview(other)
        let host = try AppKitHost(root)
        defer { host.close() }
        let button = try host.byRole(.button, name: "Clear").exactlyOne()
        let center = NSPoint(x: 90, y: 210)
        let middle = NSPoint(x: 120, y: 200)
        let outside = NSPoint(x: 270, y: 210)
        try button.sendMouse(.drag(through: [middle, outside]))
        #expect(
            first.events.map(\.type) == [.leftMouseDown, .leftMouseDragged, .leftMouseDragged, .leftMouseUp])
        let positions = first.events.map { root.convert($0.locationInWindow, from: nil) }
        #expect(positions == [center, middle, outside, outside])
        let window = try #require(root.window)
        for event in first.events {
            #expect(event.window === window)
            #expect(event.clickCount == 1)
            #expect(event.buttonNumber == 0)
            #expect(event.modifierFlags.isEmpty)
        }
        #expect(first.actions == 0)
        #expect(first.exited)
        #expect(!first.armed)
        #expect(other.events.isEmpty)
        try button.sendMouse(.drag(through: [outside, center]))
        #expect(first.actions == 1)
        #expect(first.events.count == 8)
        #expect(first.presses == 0)
        #expect(other.events.isEmpty)
        try host.checkIsolation()
    }

    @Test func aSequenceDoesNotStealFocusOrInvokeWindowDispatch() throws {
        let window = MouseWindow()
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let root = NSView()
        let field = NSTextField(frame: NSRect(x: 180, y: 70, width: 200, height: 28))
        let button = MouseButton(frame: NSRect(x: 20, y: 70, width: 120, height: 40))
        root.addSubview(field)
        root.addSubview(button)
        window.contentView = root
        window.setContentSize(NSSize(width: 480, height: 220))
        let host = try AppKitHost(window: window)
        defer { host.close() }
        let input = try host.byRole(.textField).exactlyOne()
        try input.focus()
        try host.typePrintableASCII("test")
        let editor = try #require(field.currentEditor())
        try host.byRole(.button).exactlyOne().sendMouse(.click)
        #expect(button.actions == 1)
        #expect(button.events.count == 2)
        #expect(window.mouseEvents == 0)
        #expect(window.firstResponder === editor)
        #expect(try input.isFocused)
        #expect(editor.string == "test")
        try host.checkIsolation()
    }
}

private final class MouseWindow: NSWindow {
    var mouseEvents = 0
    override func sendEvent(_ event: NSEvent) {
        if [.leftMouseDown, .leftMouseDragged, .leftMouseUp].contains(event.type) {
            mouseEvents += 1
            return
        }
        super.sendEvent(event)
    }
}

private final class FlippedGroup: NSView {
    override var isFlipped: Bool { true }
}

final class MouseButton: NSView, LocalMouseEventTarget {
    var events: [NSEvent] = []
    var ignoreRelease = false
    var presses = 0
    var actions = 0
    var armed = false
    var exited = false
    var didReceive: ((NSEvent.EventType) -> Void)?
    var doubleActions = 0
    var moveOnHit = false
    var onHit: (() -> Void)?
    var onGestureRead: (() -> Void)?

    override var gestureRecognizers: [NSGestureRecognizer] {
        get {
            let value = super.gestureRecognizers
            let callback = onGestureRead
            onGestureRead = nil
            callback?()
            return value
        }
        set { super.gestureRecognizers = newValue }
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        let hit = super.hitTest(point)
        let change = onHit
        onHit = nil
        change?()
        if moveOnHit {
            moveOnHit = false
            setFrameOrigin(NSPoint(x: -500, y: 0))
        }
        return hit
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel("Clear")
        setAccessibilityEnabled(true)
    }

    required init?(coder: NSCoder) { nil }

    override func accessibilityPerformPress() -> Bool {
        presses += 1
        actions += 1
        return true
    }

    override func mouseDown(with event: NSEvent) {
        events.append(event)
        armed = bounds.contains(convert(event.locationInWindow, from: nil))
        didReceive?(event.type)
    }

    override func mouseDragged(with event: NSEvent) {
        events.append(event)
        if !bounds.contains(convert(event.locationInWindow, from: nil)) { exited = true }
        didReceive?(event.type)
    }

    override func mouseUp(with event: NSEvent) {
        events.append(event)
        if armed && !ignoreRelease && bounds.contains(convert(event.locationInWindow, from: nil)) {
            actions += 1
            if event.clickCount == 2 { doubleActions += 1 }
        }
        armed = false
        didReceive?(event.type)
    }
}

extension MouseTests {
    @Test func noMouseDownWhenHitTestingInsertsAnOverlay() throws {
        let root = NSView()
        let button = MouseButton(frame: NSRect(x: 20, y: 70, width: 120, height: 40))
        root.addSubview(button)
        let host = try AppKitHost(root)
        defer { host.close() }
        let item = try host.byRole(.button).exactlyOne()
        button.onHit = { root.addSubview(NSView(frame: button.frame)) }
        expectFailure(.notHittable) { try item.sendMouse(.click) }
        #expect(try item.geometry.centerHit == .missed)
        #expect(button.events.isEmpty)
        #expect(button.actions == 0)
        try host.checkIsolation()
    }

    @Test func aStaleHitCannotSendMouseDownToAnOffscreenButton() throws {
        let root = NSView()
        let button = MouseButton(frame: NSRect(x: 20, y: 70, width: 120, height: 40))
        root.addSubview(button)
        let host = try AppKitHost(root)
        defer { host.close() }
        let item = try host.byRole(.button).exactlyOne()
        button.moveOnHit = true
        expectFailure(.notHittable) { try item.sendMouse(.click) }
        #expect(try item.geometry.visibleRect == .zero)
        #expect(button.events.isEmpty)
        #expect(button.actions == 0)
        try host.checkIsolation()
    }

    @Test func refusingADragDoesNotSendAPartialClick() throws {
        let view = ClickOnlyButton()
        view.setAccessibilityElement(true)
        view.setAccessibilityEnabled(true)
        view.setAccessibilityRole(.button)
        let host = try AppKitHost(view)
        defer { host.close() }
        let button = try host.byRole(.button).exactlyOne()
        expectFailure(.unsupported) {
            try button.sendMouse(.drag(through: [.init(x: 10, y: 10)]))
        }
        #expect(view.downs == 0)
        try button.sendMouse(.click)
        #expect(view.downs == 1)
        try host.checkIsolation()
    }

    @Test func rejectsUnverifiedViewsAndIncompleteHandlersBeforeMouseDown() throws {
        let button = NSButton(checkboxWithTitle: "Flag", target: nil, action: nil)
        let control = NativeOptIn(checkboxWithTitle: "Flag", target: nil, action: nil)
        let inherited = IncompleteButton()
        let ordinary = OrdinaryButton()
        for view in [inherited, ordinary] as [NSView] {
            view.setAccessibilityElement(true)
            view.setAccessibilityRole(.button)
            view.setAccessibilityEnabled(true)
        }
        for view in [button, control, inherited, ordinary] as [NSView] {
            let host = try AppKitHost(view)
            defer { host.close() }
            let item = try host.byRole(view is NSButton ? .checkBox : .button).exactlyOne()
            expectFailure(.unsupported) { try item.sendMouse(.click) }
            expectFailure(.unsupported) { try item.sendMouse(.doubleClick) }
            try host.checkIsolation()
        }
        #expect(button.state == .off)
        #expect(control.state == .off)
        #expect(inherited.downs == 0)
        #expect(ordinary.downs == 0)
    }

    @Test func ignoresNeitherOverlaysNorGestureRecognizersOrInvalidPoints() throws {
        let root = NSView()
        let button = MouseButton(frame: NSRect(x: 20, y: 70, width: 120, height: 40))
        root.addSubview(button)
        let host = try AppKitHost(root)
        defer { host.close() }
        let target = try host.byRole(.button).exactlyOne()
        let overlay = NSView(frame: button.frame)
        root.addSubview(overlay)
        expectFailure(.notHittable) { try target.sendMouse(.click) }
        overlay.removeFromSuperview()
        let child = NSView(frame: button.bounds)
        button.addSubview(child)
        expectFailure(.notHittable) { try target.sendMouse(.click) }
        child.removeFromSuperview()
        let recognizer = NSClickGestureRecognizer()
        for owner in [button, root] {
            owner.addGestureRecognizer(recognizer)
            expectFailure(.unsupported) { try target.sendMouse(.click) }
            owner.removeGestureRecognizer(recognizer)
        }
        for x in [CGFloat.nan, .infinity, -1, 641] {
            expectFailure(.unsupported) {
                try target.sendMouse(.drag(through: [.init(x: 20, y: 40), .init(x: x, y: 0)]))
            }
        }
        #expect(button.events.isEmpty)
        #expect(button.actions == 0)
        button.setAccessibilityEnabled(false)
        expectFailure(.disabled) { try target.sendMouse(.click) }
        #expect(button.events.isEmpty)
        try host.checkIsolation()
    }

    @Test func anEventCannotMoveTheRestOfItsSequenceOutOfScope() throws {
        let root = NSView()
        let group = NSView(frame: NSRect(x: 0, y: 0, width: 300, height: 120))
        group.setAccessibilityElement(true)
        group.setAccessibilityRole(.group)
        group.setAccessibilityLabel("Draft")
        root.addSubview(group)
        let view = MouseButton(frame: NSRect(x: 20, y: 20, width: 120, height: 40))
        group.addSubview(view)
        let host = try AppKitHost(root)
        defer { host.close() }
        let parent = try host.byRole(.group, name: "Draft").exactlyOne()
        let item = try host.byRole(.button, within: parent).exactlyOne()
        view.didReceive = { [weak root, weak view] _ in
            if let view { root?.addSubview(view) }
        }
        expectFailure(.stale) { try item.sendMouse(.click) }
        #expect(view.superview === root)
        #expect(view.events.map(\.type) == [.leftMouseDown])
        #expect(view.actions == 0)
        try host.checkIsolation()
    }

    @Test func aDragThatDisablesItsViewEndsDeliveryBeforeRelease() throws {
        let button = MouseButton()
        let host = try AppKitHost(button)
        defer { host.close() }
        let item = try host.byRole(.button).exactlyOne()
        button.didReceive = { [weak button] type in
            if type == .leftMouseDragged { button?.setAccessibilityEnabled(false) }
        }
        expectFailure(.disabled) {
            try item.sendMouse(.drag(through: [.init(x: 50, y: 80)]))
        }
        #expect(button.events.map(\.type) == [.leftMouseDown, .leftMouseDragged])
        #expect(button.actions == 0)
        try host.checkIsolation()
    }

    @Test func eachHandlerChecksIsolationIncludingTheLastOne() throws {
        for event in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            let button = MouseButton()
            let host = try AppKitHost(button)
            defer { host.close() }
            button.didReceive = { [weak button] type in
                if type == event { button?.window?.orderFront(nil) }
            }
            expectFailure(.isolation) { try host.byRole(.button).exactlyOne().sendMouse(.click) }
            #expect(button.window?.isVisible == false)
            #expect(button.events.count == (event == .leftMouseDown ? 1 : 2))
            #expect(button.actions == (event == .leftMouseDown ? 0 : 1))
        }
    }
}

private final class ClickOnlyButton: NSView, LocalMouseEventTarget {
    var downs = 0
    override func mouseDown(with event: NSEvent) { downs += 1 }
    override func mouseUp(with event: NSEvent) {}
}

private final class NativeOptIn: NSButton, LocalMouseEventTarget {
    override func mouseDown(with event: NSEvent) { Issue.record("Reached a native control.") }
    override func mouseUp(with event: NSEvent) { Issue.record("Reached a native control.") }
}

private final class IncompleteButton: NSView, LocalMouseEventTarget {
    var downs = 0
    override func mouseDown(with event: NSEvent) { downs += 1 }
}

private final class OrdinaryButton: NSView {
    var downs = 0
    override func mouseDown(with event: NSEvent) { downs += 1 }
    override func mouseUp(with event: NSEvent) {}
}

extension MouseTests {
    @Test func twoIndependentClicksAreDifferentFromOneDoubleClick() throws {
        let view = MouseButton()
        let host = try AppKitHost(view)
        defer { host.close() }
        let button = try host.byRole(.button).exactlyOne()
        try button.sendMouse(.click)
        try button.sendMouse(.click)
        #expect(view.events.map(\.clickCount) == [1, 1, 1, 1])
        #expect(view.doubleActions == 0)

        view.events.removeAll()
        try button.sendMouse(.doubleClick, modifiers: [.option, .shift])
        let events = view.events
        #expect(events.map(\.type) == [.leftMouseDown, .leftMouseUp, .leftMouseDown, .leftMouseUp])
        #expect(events.map(\.clickCount) == [1, 1, 2, 2])
        #expect(events.map(\.pressure) == [1, 0, 1, 0])
        #expect(events.allSatisfy { $0.buttonNumber == 0 && $0.modifierFlags == [.option, .shift] })
        let center = NSPoint(x: view.bounds.midX, y: view.bounds.midY)
        #expect(events.allSatisfy { view.convert($0.locationInWindow, from: nil) == center })
        #expect(events.allSatisfy { $0.window === view.window })
        #expect(view.actions == 4)
        #expect(view.doubleActions == 1)
        #expect(view.presses == 0)
        try host.checkIsolation()
    }

    @Test func modifierFlagsAreLocalToOneSequenceAndUnsupportedOnesStopBeforeDelivery() throws {
        let view = MouseButton()
        let host = try AppKitHost(view)
        defer { host.close() }
        let button = try host.byRole(.button).exactlyOne()
        for flag in [NSEvent.ModifierFlags.control, .capsLock, .numericPad, .function, [.control, .shift]] {
            expectFailure(.unsupported) { try button.sendMouse(.click, modifiers: flag) }
            expectFailure(.unsupported) { try button.sendMouse(.doubleClick, modifiers: flag) }
        }
        #expect(view.events.isEmpty)
        try button.sendMouse(.click, modifiers: .shift)
        try button.sendMouse(.click, modifiers: .command)
        try button.sendMouse(.drag(through: [NSPoint(x: 12, y: 34)]), modifiers: .option)
        try button.sendMouse(.click)
        #expect(
            view.events.map(\.modifierFlags) == [
                .shift, .shift, .command, .command, .option, .option, .option, [], [],
            ])
        #expect(view.events.map(\.clickCount) == Array(repeating: 1, count: 9))
        #expect(view.actions == 4)
        #expect(view.doubleActions == 0)
        try host.checkIsolation()
    }

    @Test func aDoubleClickCannotFollowAButtonOrCrossAnOverlayBetweenClicks() throws {
        for move in [true, false] {
            let root = NSView()
            let view = MouseButton(frame: NSRect(x: 20, y: 70, width: 120, height: 40))
            root.addSubview(view)
            let host = try AppKitHost(root)
            defer { host.close() }
            let button = try host.byRole(.button).exactlyOne()
            view.didReceive = { [weak view, weak root] type in
                guard type == .leftMouseUp, let view else { return }
                if move {
                    view.setFrameOrigin(NSPoint(x: 40, y: 70))
                } else {
                    root?.addSubview(NSView(frame: view.frame))
                }
            }
            expectFailure(.notHittable) { try button.sendMouse(.doubleClick) }
            #expect(view.events.map(\.clickCount) == [1, 1])
            #expect(view.actions == 1)
            #expect(view.doubleActions == 0)
            try host.checkIsolation()
        }
    }

    @Test func aDoubleClickStopsOnReplacementDisablementOrGestureInstallation() throws {
        for reason in [AppKitTestError.Reason.stale, .disabled, .unsupported] {
            let root = NSView()
            let view = MouseButton(frame: NSRect(x: 20, y: 70, width: 120, height: 40))
            let replacement = MouseButton(frame: view.frame)
            root.addSubview(view)
            let host = try AppKitHost(root)
            defer { host.close() }
            let button = try host.byRole(.button).exactlyOne()
            view.didReceive = { [weak view, weak root] type in
                guard type == .leftMouseUp, let view else { return }
                if reason == .stale {
                    root?.replaceSubview(view, with: replacement)
                } else if reason == .disabled {
                    view.setAccessibilityEnabled(false)
                } else {
                    root?.addGestureRecognizer(NSClickGestureRecognizer())
                }
            }
            expectFailure(reason) { try button.sendMouse(.doubleClick) }
            #expect(view.events.map(\.clickCount) == [1, 1])
            #expect(replacement.events.isEmpty)
            #expect(view.doubleActions == 0)
            try host.checkIsolation()
        }
    }
}
