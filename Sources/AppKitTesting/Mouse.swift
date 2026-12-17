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
    /// The left mouse events to deliver to one opted-in custom button.
    /// All positions are in host content coordinates, starting at the button's center.
    public enum MouseAction: Equatable, Sendable {
        /// One down/up pair.
        case click
        /// Two down/up pairs with click counts 1 and 2. Rechecks the center between pairs.
        case doubleClick
        /// One drag event per point, then release at the last point. Requires a nonempty path.
        case drag(through: [NSPoint])
        /// Visit 1...256 evenly spaced points and release at the exact destination.
        /// Steps control positions only. The endpoint must differ from the center.
        case linearDrag(to: NSPoint, steps: Int)
    }

    /// Calls the opted-in view's handlers directly. Each mouse-down checks
    /// the center hit, identity and gesture recognizers. The original view
    /// retains the sequence even outside its bounds. A point that moves in
    /// window coordinates or leaves the host stops the sequence.
    ///
    /// Shift, Option and Command apply to each event. No events are posted,
    /// no focus change is requested and no accessibility action is invoked.
    /// Use a visible test for routing, gesture recognition, timing or tracking.
    /// A failure can follow partial delivery. Never retry the interaction.
    public func sendMouse(_ action: MouseAction, modifiers: NSEvent.ModifierFlags = []) throws {
        host?.remember("sendMouse")
        switch action {
        case .drag(let points) where points.isEmpty:
            throw AppKitTestError(.unsupported, "A drag needs at least one point. Use .click for a click.")
        case .linearDrag(_, let steps) where !(1...256).contains(steps):
            throw AppKitTestError(.unsupported, "Provide between 1 and 256 drag steps.")
        default: break
        }
        guard modifiers.isSubset(of: [.shift, .option, .command]) else {
            throw AppKitTestError(.unsupported, "Local mouse input supports Shift, Option and Command only.")
        }
        let (host, node) = try activationTarget()
        guard let view = item as? any LocalMouseEventTarget,
            !(view is NSControl), !(view is NSText),
            [.button, .checkBox, .radioButton].contains(atLookup.role)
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
        switch action {
        case .drag(let requested): points = requested
        case .click, .doubleClick: points = []
        case .linearDrag(let end, let steps):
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
        if case .doubleClick = action {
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
