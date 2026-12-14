// SPDX-FileCopyrightText: 2026 AppKitTesting contributors
// SPDX-License-Identifier: MPL-2.0

import AppKit

/// Opts a custom view into direct, in-process mouse handler tests. Add
/// conformance in the test target only. Its overrides must return promptly
/// without waiting for events, forwarding to a tracking control, presenting
/// windows, moving the cursor or using the general pasteboard.
@MainActor
public protocol LocalMouseEventTarget: NSView {}

extension Element {
    /// Calls an opted-in custom button's left mouse handlers directly.
    /// Starts at the hit-tested center. Each point in host content coordinates
    /// adds one drag. Releases at the last point, or the center for a click.
    /// The original view retains the sequence, even outside its bounds.
    ///
    /// This never posts events, changes focus, calls an accessibility action,
    /// or drives a gesture recognizer. Use a visible test for event routing,
    /// tracking loops, timing, pressure, real drag and drop or pointer motion.
    /// An error may follow partial delivery. Never retry the interaction.
    public func sendMouseSequence(draggingThrough points: [NSPoint] = []) throws {
        let (host, node) = try activationTarget()
        guard let view = item as? any LocalMouseEventTarget,
            !(view is NSControl), !(view is NSText), [.button, .checkBox, .radioButton].contains(role)
        else {
            throw AppKitTestError(.unsupported, "Local mouse input requires an opted-in custom button view.")
        }
        try node.requireEnabled()
        try requireHandlers(on: view, dragging: !points.isEmpty)
        let mount = try host.context()
        guard points.allSatisfy({ $0.x.isFinite && $0.y.isFinite && mount.root.bounds.contains($0) }) else {
            throw AppKitTestError(.unsupported, "Provide finite drag positions within the host's content.")
        }
        try node.requireCenterHit(in: host)
        let center = NSPoint(x: view.bounds.midX, y: view.bounds.midY)
        let start = view.convert(center, to: nil)
        let path = points.map { mount.root.convert($0, to: nil) }

        func send(_ type: NSEvent.EventType, at position: NSPoint, to handler: (NSEvent) -> Void) throws {
            try revalidateActivation()
            try requireNoGestures(on: view, in: mount)
            guard
                let event = NSEvent.mouseEvent(
                    with: type, location: position, modifierFlags: [],
                    timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: mount.window.windowNumber,
                    context: nil, eventNumber: 0, clickCount: 1, pressure: type == .leftMouseUp ? 0 : 1),
                event.window === mount.window
            else {
                throw AppKitTestError(.rejected, "Could not construct a mouse event for the hosted window.")
            }
            try host.deliver { handler(event) }
        }
        try send(.leftMouseDown, at: start, to: view.mouseDown)
        for point in path { try send(.leftMouseDragged, at: point, to: view.mouseDragged) }
        try send(.leftMouseUp, at: path.last ?? start, to: view.mouseUp)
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
            guard ancestor.gestureRecognizers.isEmpty else {
                throw AppKitTestError(.unsupported, "Use a visible test for gesture recognition.")
            }
            if ancestor === mount.root { return }
            current = ancestor.superview
        }
        throw AppKitTestError(.stale, "The mouse receiver left the hosted content.")
    }
}
