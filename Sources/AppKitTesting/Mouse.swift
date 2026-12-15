// SPDX-FileCopyrightText: 2026 AppKitTesting contributors
// SPDX-License-Identifier: MPL-2.0

import AppKit

/// Opts a custom view into direct, in-process mouse handler tests. Add
/// conformance in the test target only. Its overrides must return promptly
/// without waiting for events, forwarding to a tracking control, presenting
/// windows, moving the cursor or using the general pasteboard.
@MainActor
public protocol LocalMouseEventTarget: NSView {}

extension AppKitHost.Mount {
    // Cell tracking and direct handlers must see the same window association.
    // Reading the window number can run fixture code. Check the receiver after
    // constructing the event, even if the window itself stayed the same.
    @MainActor
    func mouseEvent(
        _ type: NSEvent.EventType, at position: NSPoint, modifiers: NSEvent.ModifierFlags, count: Int
    ) -> NSEvent? {
        let number = window.windowNumber
        guard number > 0,
            let event = NSEvent.mouseEvent(
                with: type, location: position, modifierFlags: modifiers,
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: number,
                context: nil, eventNumber: 0, clickCount: count, pressure: type == .leftMouseUp ? 0 : 1),
            event.window === window
        else { return nil }
        return event
    }
}

extension Element {
    /// Calls an opted-in custom button's left mouse handlers directly.
    /// Starts at the hit-tested center. Each point in host content coordinates
    /// adds one drag. Releases at the last point, or the center for a click.
    /// The original view retains the sequence, even outside its bounds.
    /// A drag point that leaves the host or moves in window coordinates
    /// during validation or delivery stops the sequence with a stale error.
    /// Each event requires a window that accepts mouse events and rechecks
    /// scope and enabled state around gesture inspection. Each mouse-down
    /// checks the original query and gesture recognizers between two center
    /// hit tests. Validation cost grows with the tree and path.
    ///
    /// This never posts events, changes focus, calls an accessibility action,
    /// or drives a gesture recognizer. Use a visible test for event routing,
    /// tracking loops, timing, pressure, real drag and drop or pointer motion.
    /// An error may follow partial delivery. Never retry the interaction.
    public func sendMouseSequence(draggingThrough points: [NSPoint] = []) throws {
        try sendMouseSequence(draggingThrough: points, modifiers: [])
    }

    /// Sends a single direct click or drag with the same Shift, Command or
    /// Option flags on each event. This does not send flagsChanged events or
    /// change the state of the keyboard. Control-click needs a visible test.
    public func sendMouseSequence(
        draggingThrough points: [NSPoint] = [], modifiers: NSEvent.ModifierFlags
    ) throws {
        try deliverMouseEvents(.single(points), modifiers: modifiers)
    }

    /// Drags from the hit-tested center of an opted-in custom button to a
    /// different point in host content coordinates. Calls mouseDragged once
    /// per evenly spaced step (1...256), then mouseUp at the exact endpoint.
    /// Use multiple steps for handlers that react to intermediate locations.
    ///
    /// The steps control position only. They do not simulate timing,
    /// coalescing, a gesture recognizer or system drag and drop. The same
    /// checks and partial delivery rules as sendMouseSequence apply.
    public func sendLinearDrag(
        to point: NSPoint, steps: Int, modifiers: NSEvent.ModifierFlags = []
    ) throws {
        // Bound generated work before allocating a path or invoking a handler.
        guard (1...256).contains(steps) else {
            throw AppKitTestError(.unsupported, "Provide between 1 and 256 drag steps.")
        }
        try deliverMouseEvents(.linear(point, steps), modifiers: modifiers)
    }

    /// Delivers two down/up pairs with click counts 1 and 2 to the same
    /// opted-in view, at the same center. Rechecks the hit before the second
    /// pair. Earlier effects survive an error. Never retry the interaction.
    /// Use this to test clickCount handlers. System timing, gesture recognition
    /// and window dispatch require a visible test.
    public func sendDoubleClick(modifiers: NSEvent.ModifierFlags = []) throws {
        try deliverMouseEvents(.doubleClick, modifiers: modifiers)
    }

    private enum MouseSequence {
        case single([NSPoint])
        case linear(NSPoint, Int)
        case doubleClick
    }

    private func deliverMouseEvents(_ sequence: MouseSequence, modifiers: NSEvent.ModifierFlags) throws {
        guard modifiers.isSubset(of: [.shift, .option, .command]) else {
            throw AppKitTestError(.unsupported, "Local mouse input supports Shift, Option and Command only.")
        }
        let (host, node) = try activationTarget()
        guard let view = item as? any LocalMouseEventTarget,
            !(view is NSControl), !(view is NSText), [.button, .checkBox, .radioButton].contains(role)
        else {
            throw AppKitTestError(.unsupported, "Local mouse input requires an opted-in custom button view.")
        }
        try node.requireEnabled()
        let mount = try host.context()
        func center() -> NSPoint {
            view.convert(NSPoint(x: view.bounds.midX, y: view.bounds.midY), to: nil)
        }
        let start = center()
        let points: [NSPoint]
        switch sequence {
        case .single(let requested): points = requested
        case .doubleClick: points = []
        case .linear(let end, let steps):
            let origin = mount.root.convert(start, from: nil)
            guard end != origin else {
                throw AppKitTestError(.unsupported, "The drag must move away from the center.")
            }
            points = (1...steps).map { step in
                if step == steps { return end }
                let progress = CGFloat(step) / CGFloat(steps)
                return NSPoint(
                    x: origin.x + (end.x - origin.x) * progress,
                    y: origin.y + (end.y - origin.y) * progress)
            }
        }
        try requireHandlers(on: view, dragging: !points.isEmpty)
        guard points.allSatisfy({ $0.x.isFinite && $0.y.isFinite && mount.root.bounds.contains($0) }) else {
            throw AppKitTestError(.unsupported, "Provide finite drag positions within the host's content.")
        }
        let path = points.map { mount.root.convert($0, to: nil) }

        func requirePosition(_ point: NSPoint, _ position: NSPoint) throws {
            guard mount.root.bounds.contains(point), mount.root.convert(point, to: nil) == position else {
                throw AppKitTestError(.stale, "The requested drag point moved or left the hosted content.")
            }
        }

        func requireReceiver() throws {
            // Do not inspect a view that a previous event moved elsewhere.
            // A recognizer getter can itself change eligibility or ownership.
            try revalidateActivation()
            try requireNoGestures(on: view, in: mount)
            try node.requireEnabled()
        }

        func send(
            _ type: NSEvent.EventType, at position: NSPoint, from point: NSPoint? = nil, count: Int,
            to handler: (NSEvent) -> Void
        ) throws {
            // Reading a borrowed window's number can change the receiver or
            // cover the click. Construct the event before checking delivery.
            guard let event = mount.mouseEvent(type, at: position, modifiers: modifiers, count: count) else {
                throw AppKitTestError(.rejected, "Could not construct a mouse event for the hosted window.")
            }
            // Inspecting gestures can cover the next click. Conversely a hit
            // or another getter can install a recognizer on the current path.
            try requireReceiver()
            if type == .leftMouseDown {
                try requireCenterHit(of: node, in: host) {
                    // The first hit can trigger a gesture update which reuses
                    // the row or installs a cover. Resolve the original query
                    // after that update and before the confirming hit.
                    try requireNoGestures(on: view, in: mount)
                    try revalidateActivation()
                }
            }
            try requireReceiver()
            if type == .leftMouseDown, center() != start {
                throw AppKitTestError(.notHittable, "The control's center moved before mouse down.")
            }
            if type == .leftMouseDown {
                // A hit can resize the host without moving the button.
                for (point, position) in zip(points, path) { try requirePosition(point, position) }
            } else if let point {
                try requirePosition(point, position)
            }
            try host.deliver(requiringMouseInput: true) { handler(event) }
        }
        try send(.leftMouseDown, at: start, count: 1, to: view.mouseDown)
        for (point, position) in zip(points, path) {
            try send(.leftMouseDragged, at: position, from: point, count: 1, to: view.mouseDragged)
        }
        try send(.leftMouseUp, at: path.last ?? start, from: points.last, count: 1, to: view.mouseUp)
        if case .doubleClick = sequence {
            try send(.leftMouseDown, at: start, count: 2, to: view.mouseDown)
            try send(.leftMouseUp, at: start, count: 2, to: view.mouseUp)
        }
    }

    // An inherited NSView handler can forward along the responder chain.
    // Check every required override before delivering even the first event.
    private func requireHandlers(on view: NSView, dragging: Bool) throws {
        var selectors = [#selector(NSView.mouseDown(with:)), #selector(NSView.mouseUp(with:))]
        if dragging { selectors.append(#selector(NSView.mouseDragged(with:))) }
        for selector in selectors where view.method(for: selector) == NSView.instanceMethod(for: selector) {
            throw AppKitTestError(.unsupported, "The custom view must override \(selector) locally.")
        }
    }

    private func requireNoGestures(on view: NSView, in mount: AppKitHost.Mount) throws {
        var current: NSView? = view
        while let ancestor = current {
            guard ancestor.window === mount.window else { break }
            let parent = ancestor.superview
            guard ancestor.gestureRecognizers.isEmpty else {
                throw AppKitTestError(.unsupported, "Use a visible test for gesture recognition.")
            }
            guard ancestor.superview === parent, ancestor.window === mount.window else { break }
            if ancestor === mount.root { return }
            current = parent
        }
        throw AppKitTestError(.stale, "The mouse receiver left the hosted content.")
    }
}
