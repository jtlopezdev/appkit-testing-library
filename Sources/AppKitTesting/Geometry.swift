// SPDX-FileCopyrightText: 2026 AppKitTesting contributors
// SPDX-License-Identifier: MPL-2.0

import AppKit

/// A local view measurement in the hosted content view's coordinate system.
/// Rectangles use points. Scrolling or changing the layout requires another read.
public struct ElementGeometry: Equatable, Sendable {
    /// Bounds of the whole native view, converted to content coordinates.
    public let frame: NSRect
    /// The part inside the view and host after clipping, or zero if fully clipped.
    /// Overlapping siblings do not change this rect.
    public let visibleRect: NSRect
    /// A descendant can be AppKit's implementation view or an intercepting
    /// overlay. Treat it as inconclusive until a visible pointer test.
    public enum CenterHit: String, Sendable {
        /// The view or its active editor received the hit. Button cells must allow tracking.
        case target
        /// A subview received the hit. A strict action cannot assume it forwards the event.
        case descendant
        /// The midpoint failed local clipping, window, view or button tracking checks.
        case missed
    }
    /// The local hit-test result at the center of the full view bounds.
    public let centerHit: CenterHit

    /// Whether the window accepts mouse input and the center hits this view
    /// or its active field editor. Native buttons also require their cell's
    /// tracking area to contain the center.
    public var isCenterHittable: Bool { centerHit == .target }
}

extension Element {
    /// Measures a native view or its primary cell after laying out the current tree.
    /// Virtual elements have no backing view. This does not test screen occlusion,
    /// pointer tracking, or whether a control is enabled. An unstable center
    /// hit or a change in the view's geometry throws `.notHittable`. Rechecks
    /// layout, identity and scope between a positive hit and its confirmation.
    public func geometry() throws -> ElementGeometry {
        let (host, node) = try live()
        return try measure(node, in: host, forActivation: false)
    }

    func requireCenterHit(
        of node: Node, in host: AppKitHost, beforeConfirmation check: () throws -> Void = {}
    ) throws {
        let measurement = try measure(node, in: host, forActivation: true, beforeConfirmation: check)
        guard measurement.isCenterHittable else {
            throw AppKitTestError(
                .notHittable,
                "The center of \(role.rawValue) \(name?.debugDescription ?? "<unnamed>") does not hit its target."
            )
        }
    }

    private func measure(
        _ node: Node, in host: AppKitHost, forActivation: Bool,
        beforeConfirmation check: () throws -> Void = {}
    ) throws -> ElementGeometry {
        let measurement = try node.geometry(in: host.context()) {
            // A hit can schedule layout. A neighboring getter can also install
            // an overlay without moving or reparenting the original control.
            _ = try live(forActivation: forActivation)
            try check()
        }
        try host.checkIsolation()
        return measurement
    }
}

extension Node {
    fileprivate func geometry(in mount: AppKitHost.Mount, revalidate: () throws -> Void) throws
        -> ElementGeometry
    {
        guard let view, item === view || item === (view as? NSControl)?.cell else {
            throw AppKitTestError(.unsupported, "Geometry requires a native view or its primary cell.")
        }
        let bounds = view.bounds
        let frame = view.convert(bounds, to: mount.root)
        // A view that draws beyond its bounds may report its entire ancestor's clip.
        let clip = view.visibleRect.intersection(bounds)
        let visible =
            clip.isEmpty ? .zero : view.convert(clip, to: mount.root).intersection(mount.root.bounds)
        let center = NSPoint(x: bounds.midX, y: bounds.midY)
        let inside = clip.contains(center) && visible.contains(view.convert(center, to: mount.root))
        let hit =
            inside && !mount.window.ignoresMouseEvents
            ? centerHit(view, center: center, in: mount) : .missed
        func checkPosition() throws {
            if hit != .missed, mount.window.ignoresMouseEvents {
                throw AppKitTestError(.notHittable, "The window stopped accepting mouse events.")
            }
            guard view.window === mount.window, view.bounds == bounds,
                view.convert(bounds, to: mount.root) == frame,
                view.visibleRect.intersection(bounds) == clip
            else {
                throw AppKitTestError(
                    .notHittable, "The control moved or its clipping changed during hit testing.")
            }
        }
        try checkPosition()
        // Confirm a positive hit after the tree update. Never retry a miss.
        if hit == .target {
            try revalidate()
            try checkPosition()
            guard centerHit(view, center: center, in: mount) == hit else {
                throw AppKitTestError(.notHittable, "The control lost its center hit during hit testing.")
            }
            try checkPosition()
        }
        return ElementGeometry(
            frame: frame, visibleRect: visible.isEmpty ? .zero : visible, centerHit: hit)
    }

    private func centerHit(_ view: NSView, center: NSPoint, in mount: AppKitHost.Mount)
        -> ElementGeometry.CenterHit
    {
        let point = view.convert(center, to: mount.root.superview)
        guard let hit = mount.root.hitTest(point) else { return .missed }
        if hit !== view {
            if (view as? NSControl)?.currentEditor() === hit { return .target }
            return hit.isDescendant(of: view) ? .descendant : .missed
        }
        guard let button = view as? NSButton else { return .target }
        guard let cell = button.cell,
            let event = NSEvent.mouseEvent(
                with: .leftMouseDown, location: button.convert(center, to: nil), modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: mount.window.windowNumber,
                context: nil, eventNumber: 0, clickCount: 1, pressure: 1
            )
        else { return .missed }
        return cell.hitTest(for: event, in: button.bounds, of: button).contains(.trackableArea)
            ? .target : .missed
    }
}
