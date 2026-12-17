// SPDX-FileCopyrightText: 2026 AppKitTesting contributors
// SPDX-License-Identifier: MPL-2.0

import AppKit

extension Element {
    /// A local view measurement in the hosted content view's coordinate system.
    /// Rectangles use points. Scrolling or changing the layout requires another read.
    public struct Geometry: Equatable, Sendable {
        /// Bounds of the whole native view, converted to content coordinates.
        public let frame: NSRect
        /// The part inside the view and host after clipping, or zero if fully clipped.
        /// Overlapping siblings do not change this rect.
        public let visibleRect: NSRect
        /// A descendant can be AppKit's implementation view or an intercepting
        /// overlay. Treat it as inconclusive until a visible pointer test.
        public enum CenterHit: String, Sendable {
            /// The view or its active editor received the hit. Button cells must allow tracking
            /// at the locations described by `centerHit`.
            case target
            /// A subview received the hit. A strict action cannot assume it forwards the event.
            case descendant
            /// The midpoint failed local clipping, window, view or button tracking checks.
            case missed
        }
        /// A target hit requires a window accepting mouse input and a hit on the view
        /// or its active field editor. For an `NSButton`, the view must also
        /// receive the center of its accessibility frame, its nonzero activation
        /// point and any nonzero cell activation point inside the button.
        /// At each location, including the native center, the cell must track
        /// the point and all nearest whole points in window coordinates.
        /// If all the nearest points miss the view, at least one other corner
        /// of the enclosing one-point rectangle must reach the button.
        /// The cell must track every such corner that reaches it. Its test
        /// event must identify the hosted window. The original view locations
        /// are checked again after tracking and the last tree update.
        public let centerHit: CenterHit
    }

    /// Measures a native view or its primary cell after laying out the current tree.
    /// A button can deny accessibility position inspection, which throws
    /// `.unsupported`. Virtual elements have no backing view.
    /// This does not test screen occlusion, pointer tracking or whether
    /// a control is enabled. An unstable center hit or a change in the view's
    /// geometry throws `.notHittable`. Rechecks layout, identity and scope
    /// between a positive hit and its confirmation.
    /// Each access rechecks the live tree. Bind the result to reuse one reading.
    public var geometry: Geometry {
        get throws {
            let (host, node) = try live()
            return try measure(node, in: host, forActivation: false)
        }
    }

    func requireCenterHit(
        of node: Node, in host: AppKitHost, beforeConfirmation check: () throws -> Void = {}
    ) throws {
        let measurement = try measure(node, in: host, forActivation: true, beforeConfirmation: check)
        guard measurement.centerHit == .target else {
            throw AppKitTestError(
                .notHittable,
                "The center of \(atLookup.role.rawValue) \(atLookup.name?.debugDescription ?? "<unnamed>") does not hit its target."
            )
        }
    }

    private func measure(
        _ node: Node, in host: AppKitHost, forActivation: Bool,
        beforeConfirmation check: () throws -> Void = {}
    ) throws -> Geometry {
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

// Keep the reported coordinates in screen space for the stability check.
// A fixture can replace its button cell while answering any of these reads.
@MainActor
private struct ButtonPositions: Equatable {
    let frame: NSRect
    let activation: NSPoint
    let cellActivation: NSPoint
    let windowOrigin: NSPoint

    init(_ button: NSButton, cell: NSCell, in window: NSWindow) throws {
        func requireOwner() throws {
            guard button.window === window, button.cell === cell, cell.controlView === button,
                !window.ignoresMouseEvents
            else {
                throw AppKitTestError(.notHittable, "The button lost its cell or window.")
            }
        }
        func requireAccess(_ selector: Selector) throws {
            try requireOwner()
            let permitted = button.isAccessibilitySelectorAllowed(selector)
            try requireOwner()
            guard permitted, cell.isAccessibilitySelectorAllowed(selector) else {
                throw AppKitTestError(.unsupported, "A button denied accessibility position inspection.")
            }
            try requireOwner()
        }
        let frameSelector = #selector(
            NSAccessibilityProtocol.accessibilityFrame as (any NSAccessibilityProtocol) -> () -> NSRect)
        let pointSelector = #selector(NSAccessibilityProtocol.accessibilityActivationPoint)
        windowOrigin = window.frame.origin
        try requireAccess(frameSelector)
        frame = button.accessibilityFrame()
        try requireAccess(pointSelector)
        activation = button.accessibilityActivationPoint()
        try requireAccess(pointSelector)
        cellActivation = cell.accessibilityActivationPoint()
        try requireAccess(frameSelector)
        try requireAccess(pointSelector)
    }

    func locations(
        from center: NSPoint, of button: NSButton, in window: NSWindow
    ) -> [NSPoint]? {
        guard frame.size.width > 0, frame.size.height > 0,
            frame.midX.isFinite, frame.midY.isFinite,
            activation.x.isFinite, activation.y.isFinite,
            cellActivation.x.isFinite, cellActivation.y.isFinite
        else { return nil }

        var points = [center]
        func include(_ point: NSPoint) {
            if !points.contains(point) { points.append(point) }
        }
        // A frame can have the same size as the view yet shift the
        // click just beyond the edge of the cell's tracking area.
        let rect = window.convertFromScreen(frame)
        include(NSPoint(x: rect.midX, y: rect.midY))
        if activation != .zero {
            include(window.convertPoint(fromScreen: activation))
        }
        // Some stock cells return an image-relative point even when the
        // window moves. Only use a cell's screen point inside its button.
        if cellActivation != .zero {
            let point = window.convertPoint(fromScreen: cellActivation)
            if button.bounds.contains(button.convert(point, from: nil)) { include(point) }
        }
        return points
    }
}

extension Node {
    fileprivate func geometry(in mount: AppKitHost.Mount, revalidate: () throws -> Void) throws
        -> Element.Geometry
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
        let button = view as? NSButton
        let cell = button?.cell
        let windowCenter = button?.convert(center, to: nil)
        let canHit = inside && !mount.window.ignoresMouseEvents

        func checkLayout(requireMouse: Bool = true) throws {
            if requireMouse, mount.window.ignoresMouseEvents {
                throw AppKitTestError(.notHittable, "The window stopped accepting mouse events.")
            }
            guard view.window === mount.window, view.bounds == bounds,
                view.convert(bounds, to: mount.root) == frame,
                view.visibleRect.intersection(bounds) == clip,
                button?.cell === cell, button?.convert(center, to: nil) == windowCenter
            else {
                throw AppKitTestError(
                    .notHittable, "The control, cell or clipping changed during hit testing.")
            }
        }

        func positions() throws -> ButtonPositions? {
            guard canHit, let button, let cell else { return nil }
            let result = try ButtonPositions(button, cell: cell, in: mount.window)
            try checkLayout()
            return result
        }
        let reported = try positions()

        func checkPosition(requireMouse: Bool = true) throws {
            try checkLayout(requireMouse: requireMouse)
            if let reported, try positions() != reported {
                throw AppKitTestError(.notHittable, "The button's reported click locations changed.")
            }
        }

        func centerHit(confirming: Bool = false) throws -> Element.Geometry.CenterHit {
            let point = view.convert(center, to: mount.root.superview)
            guard let hit = mount.root.hitTest(point) else { return .missed }
            if hit !== view {
                if (view as? NSControl)?.currentEditor() === hit { return .target }
                return hit.isDescendant(of: view) ? .descendant : .missed
            }
            guard let button else { return .target }
            guard let cell, let windowCenter, windowCenter.x.isFinite, windowCenter.y.isFinite else {
                return .missed
            }
            func reachesButton(_ location: NSPoint) throws -> Bool {
                try checkPosition()
                let local = button.convert(location, from: nil)
                guard clip.contains(local), visible.contains(button.convert(local, to: mount.root)) else {
                    return false
                }
                return mount.root.hitTest(button.convert(local, to: mount.root.superview)) === button
            }
            func tracks(_ location: NSPoint) throws -> Bool {
                // View and cell hit tests can replace the cell or move its
                // owner. Check the receiver before each local probe.
                try checkLayout()
                guard let event = mount.mouseEvent(.leftMouseDown, at: location, modifiers: [], count: 1)
                else { return false }
                try checkPosition()
                return cell.hitTest(for: event, in: bounds, of: button).contains(.trackableArea)
            }
            // The first view hit can move the control into another window.
            // Check ownership before converting even a single cell point.
            try checkLayout()
            guard let points = reported?.locations(from: windowCenter, of: button, in: mount.window)
            else { return .missed }
            for point in points {
                guard point.x.isFinite, point.y.isFinite else { return .missed }
                if point != windowCenter, try !reachesButton(point) { return .missed }
                guard try tracksCenter(point, reachesButton: reachesButton, tracks: tracks)
                else { return .missed }
            }
            // A cell can schedule layout or change the next accessibility
            // read. Apply that update before the final view hits. Never
            // re-probe a missed location.
            if confirming {
                try checkPosition()
                try revalidate()
            }
            for point in points {
                guard try reachesButton(point) else { return .missed }
            }
            return .target
        }

        let hit = canHit ? try centerHit() : .missed
        try checkPosition(requireMouse: hit != .missed)
        // Confirm a positive hit after the tree update. Never retry a miss.
        if hit == .target {
            try revalidate()
            try checkPosition()
            guard try centerHit(confirming: true) == hit else {
                throw AppKitTestError(.notHittable, "The control lost its center hit during hit testing.")
            }
            try checkPosition()
        }
        return Element.Geometry(
            frame: frame, visibleRect: visible.isEmpty ? .zero : visible, centerHit: hit)
    }

    private func tracksCenter(
        _ center: NSPoint, reachesButton: (NSPoint) throws -> Bool, tracks: (NSPoint) throws -> Bool
    ) rethrows -> Bool {
        guard try tracks(center) else { return false }
        if center.x.rounded() == center.x, center.y.rounded() == center.y { return true }

        // An element click can land on either side of a half-point tie.
        // Round in window coordinates, including any fractional frame origin.
        func nearest(_ value: CGFloat) -> [CGFloat] {
            let lower = value.rounded(.down)
            return value - lower == 0.5 ? [lower, lower + 1] : [value.rounded()]
        }
        let xs = nearest(center.x)
        let ys = nearest(center.y)
        var reachable = false
        for x in xs {
            for y in ys {
                let point = NSPoint(x: x, y: y)
                guard try tracks(point) else { return false }
                if try reachesButton(point) { reachable = true }
            }
        }
        if reachable { return true }

        // A sibling covering the nearest point can displace a click to the
        // opposite side of the center. Check the remaining corners of this
        // one-point rectangle. Never search farther or retry a missed click.
        func enclosing(_ value: CGFloat) -> [CGFloat] {
            let low = value.rounded(.down)
            return low == value ? [low] : [low, low + 1]
        }
        for x in enclosing(center.x) {
            for y in enclosing(center.y) where !xs.contains(x) || !ys.contains(y) {
                let point = NSPoint(x: x, y: y)
                if try reachesButton(point) {
                    guard try tracks(point) else { return false }
                    reachable = true
                }
            }
        }
        return reachable
    }
}

/// A local clipping calculation without button tracking or hit testing.
struct ViewRegion: Equatable {
    let frame: NSRect
    let visible: NSRect
    private let ancestors: [Boundary]

    private struct Boundary: Equatable {
        let identity: ObjectIdentifier
        let frame: NSRect
        let clips: Bool
    }

    @MainActor init(_ view: NSView, in root: NSView) {
        let bounds = view.bounds
        frame = view.convert(bounds, to: root)
        ancestors = Self.boundaries(of: view, in: root)
        let clip = view.visibleRect.intersection(bounds)
        let rect = clip.isEmpty ? .zero : view.convert(clip, to: root).intersection(root.bounds)
        visible = rect.isEmpty ? .zero : rect
    }

    // Check the native clip path without invoking either visibleRect override
    // again. A peer can resize a clipping ancestor without moving this view.
    @MainActor func stillApplies(to view: NSView, in root: NSView) -> Bool {
        view.window === root.window && !view.isHiddenOrHasHiddenAncestor
            && (view === root || view.isDescendant(of: root))
            && view.convert(view.bounds, to: root) == frame
            && Self.boundaries(of: view, in: root) == ancestors
    }

    @MainActor private static func boundaries(of view: NSView, in root: NSView) -> [Boundary] {
        var path: [Boundary] = []
        var parent = view === root ? nil : view.superview
        while let ancestor = parent {
            path.append(
                Boundary(
                    identity: ObjectIdentifier(ancestor),
                    frame: ancestor.convert(ancestor.bounds, to: root), clips: ancestor.clipsToBounds))
            if ancestor === root { break }
            parent = ancestor.superview
        }
        return path
    }
}

extension Element {
    /// Whether two native views in this host have a positive-area intersection
    /// after clipping. This tests rectangles, independent of paint or z-order.
    public func overlaps(_ other: Element) throws -> Bool {
        guard let host else { throw AppKitTestError(.closed, "The host has been released.") }
        guard other.host === host else {
            throw AppKitTestError(.invalidHost, "Overlap requires two elements in the same host.")
        }
        return try host.checkedObservation {
            let root = try host.context().root
            @MainActor func views() throws -> (NSView, NSView) {
                let tree = try host.traversal()
                return try (nativeView(in: host, tree: tree), other.nativeView(in: host, tree: tree))
            }
            let (left, right) = try views()
            let first = ViewRegion(left, in: root)
            let second = ViewRegion(right, in: root)
            _ = try views()
            guard ViewRegion(left, in: root) == first, ViewRegion(right, in: root) == second else {
                throw AppKitTestError(.stale, "The layout changed while checking overlap.")
            }
            // A visibleRect override on either view can remove or move its peer.
            _ = try views()
            guard first.stillApplies(to: left, in: root), second.stillApplies(to: right, in: root) else {
                throw AppKitTestError(
                    .stale, "A view or its clipping changed during the final overlap check.")
            }
            let intersection = first.visible.intersection(second.visible)
            return !intersection.isEmpty
        }
    }

    private func nativeView(in host: AppKitHost, tree: Node.Traversal) throws -> NSView {
        let node = try resolve(in: host, traversal: tree)
        guard let view = node.view, node.item === view || node.item === (view as? NSControl)?.cell else {
            throw AppKitTestError(.unsupported, "Overlap requires native views or their primary cells.")
        }
        return view
    }
}
