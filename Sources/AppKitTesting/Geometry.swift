import AppKit

/// A local view measurement in the hosted content view's coordinate system.
/// Rectangles use points. Scrolling or changing the layout requires another read.
public struct ElementGeometry: Equatable, Sendable {
    /// Bounds of the whole native view, converted to content coordinates.
    public let frame: NSRect
    /// The part inside the view and host after clipping, or zero if fully clipped.
    /// Overlapping siblings do not change this rect.
    public let visibleRect: NSRect
    /// Whether the center hits this view or its active field editor. Native buttons
    /// also require their cell's tracking area to contain the center.
    public let isCenterHittable: Bool
}

extension Element {
    /// Measures a native view or its primary cell after laying out the current tree.
    /// Virtual elements have no backing view. This does not test screen occlusion,
    /// pointer tracking, or whether a control is enabled.
    public func geometry() throws -> ElementGeometry {
        let (host, node) = try live()
        let measurement = try node.geometry(in: host.context())
        try host.checkIsolation()
        return measurement
    }
}

extension Node {
    func geometry(in mount: AppKitHost.Mount) throws -> ElementGeometry {
        guard let view, item === view || item === (view as? NSControl)?.cell else {
            throw AppKitTestError(.unsupported, "Geometry requires a native view or its primary cell.")
        }
        let frame = view.convert(view.bounds, to: mount.root)
        // A view that draws beyond its bounds may report its entire ancestor's clip.
        let clip = view.visibleRect.intersection(view.bounds)
        let visible =
            clip.isEmpty ? .zero : view.convert(clip, to: mount.root).intersection(mount.root.bounds)
        let center = NSPoint(x: view.bounds.midX, y: view.bounds.midY)
        let hit =
            clip.contains(center) && visible.contains(view.convert(center, to: mount.root))
            && hitsTarget(view, center: center, in: mount)
        return ElementGeometry(
            frame: frame, visibleRect: visible.isEmpty ? .zero : visible, isCenterHittable: hit)
    }

    private func hitsTarget(_ view: NSView, center: NSPoint, in mount: AppKitHost.Mount) -> Bool {
        let point = view.convert(center, to: mount.root.superview)
        guard let hit = mount.root.hitTest(point) else { return false }
        if hit !== view { return (view as? NSControl)?.currentEditor() === hit }
        guard let button = view as? NSButton else { return true }
        guard let cell = button.cell,
            let event = NSEvent.mouseEvent(
                with: .leftMouseDown, location: button.convert(center, to: nil), modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: mount.window.windowNumber,
                context: nil, eventNumber: 0, clickCount: 1, pressure: 1
            )
        else { return false }
        return cell.hitTest(for: event, in: button.bounds, of: button).contains(.trackableArea)
    }
}
