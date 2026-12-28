// SPDX-FileCopyrightText: 2026 AppKitTesting contributors
// SPDX-License-Identifier: MPL-2.0

import AppKit

extension AppKitHost {
    /// Check which of the supplied native views have a pending layer update
    /// immediately after one synchronous action. Returns one flag per element,
    /// in input order. Each view needs a distinct, initially clean layer.
    /// Establish the starting image separately, for example with sampleDrawing.
    ///
    /// This neither clears nor forces a redraw. A pending update can concern
    /// another region. An update already consumed during the action, an
    /// ancestor's redraw or later async work can escape the check. Verify the
    /// drawing separately and use a visible test for the displayed frame.
    /// An error can follow the action. Never retry it.
    public func observeLayerInvalidation(of elements: [Element], during action: () throws -> Void) throws
        -> [Bool]
    {
        let root = try context().root
        return try checkedObservation {
            let probes = try elements.map { try LayerProbe($0, host: self, root: root) }
            guard !probes.isEmpty, Set(probes.map { ObjectIdentifier($0.layer) }).count == probes.count
            else { throw AppKitTestError(.unsupported, "Provide one or more distinct layers.") }
            for probe in probes { try probe.confirm(in: root) }
            // Even the isolation getters can invalidate a layer. Sample
            // cleanliness at action entry, after all window checks.
            try checkIsolation()
            guard probes.allSatisfy({ !$0.layer.needsDisplay() }) else {
                throw AppKitTestError(.rejected, "A layer already needs display. Establish a clean baseline.")
            }
            try action()
            // Read every bit before another traversal can run layout or
            // accessibility getters. Reject changes during revalidation.
            let pending = probes.map { $0.layer.needsDisplay() }
            try checkIsolation()
            for probe in probes { try probe.confirm(in: root) }
            guard pending == probes.map({ $0.layer.needsDisplay() }) else {
                throw AppKitTestError(.stale, "Layer invalidation changed during observation.")
            }
            return pending
        }
    }
}

@MainActor
private struct LayerProbe {
    let element: Element
    let view: NSView
    let layer: CALayer
    let area: DrawingArea

    init(_ element: Element, host: AppKitHost, root: NSView) throws {
        guard element.host === host else {
            throw AppKitTestError(.isolation, "All layers must belong to this host.")
        }
        let (_, node) = try element.live()
        guard let view = node.view, element.item === view, let layer = view.layer,
            node.subrole != .secureTextField, AccessibilityAttributes(node.item).allowsValue
        else { throw AppKitTestError(.unsupported, "Use an unrestricted native view with a backing layer.") }
        self.element = element
        self.view = view
        self.layer = layer
        area = DrawingArea(view, in: root)
    }

    func confirm(in root: NSView) throws {
        let (_, node) = try element.live()
        guard node.view === view, AccessibilityAttributes(node.item).allowsValue,
            view.layer === layer, DrawingArea(view, in: root) == area
        else { throw AppKitTestError(.stale, "The original layer or its drawing area changed.") }
    }
}

extension Element {
    /// One offscreen sRGB sample. Check opacity before comparing colors.
    public struct DrawingPixel: Equatable, Sendable {
        public let red: CGFloat
        public let green: CGFloat
        public let blue: CGFloat
        public let alpha: CGFloat
    }

    /// Ask the host content to redraw a small square, including overlapping
    /// siblings. Coordinates are fractions in 0..<1 from the top left of the
    /// element's full frame. Radius is in backing pixels, from 0 through 16.
    /// Returns (2 × radius + 1)² sRGB pixels in row order from the top left.
    /// The entire patch must fit inside the clipped frame.
    ///
    /// This calls fixture drawing code. It cannot verify invalidation, animations,
    /// window compositing or pixels on screen. Secure fields cannot be sampled
    /// directly. Use synthetic content throughout, including overlapping views.
    public func sampleDrawing(at position: NSPoint = NSPoint(x: 0.5, y: 0.5), radius: Int = 0) throws
        -> [DrawingPixel]
    {
        guard (0..<1).contains(position.x), (0..<1).contains(position.y), (0...16).contains(radius) else {
            throw AppKitTestError(.unsupported, "Use coordinates in 0..<1 and a pixel radius in 0...16.")
        }
        let (host, node) = try live()
        guard let view = node.view, item === view || item === (view as? NSControl)?.cell,
            atLookup.subrole != .secureTextField, node.subrole != .secureTextField,
            AccessibilityAttributes(node.item).allowsValue
        else {
            throw AppKitTestError(
                .unsupported, "Drawing requires an unrestricted native view or primary cell.")
        }
        let cell = (view as? NSControl)?.cell
        let root = try host.context().root
        return try host.checkedObservation {
            let area = DrawingArea(view, in: root)
            let patch = try area.patch(at: position, radius: radius, in: root)
            let side = 2 * radius + 1
            @MainActor func confirm() throws {
                let (_, current) = try live()
                guard current.view === view, current.subrole != .secureTextField,
                    AccessibilityAttributes(current.item).allowsValue,
                    (view as? NSControl)?.cell === cell, DrawingArea(view, in: root) == area
                else {
                    throw AppKitTestError(.stale, "The element or its drawing area changed during sampling.")
                }
                try host.checkIsolation()
            }
            try confirm()
            guard let image = root.bitmapImageRepForCachingDisplay(in: patch),
                image.pixelsWide == side, image.pixelsHigh == side
            else { throw AppKitTestError(.rejected, "AppKit could not allocate the requested pixel patch.") }
            try confirm()
            root.cacheDisplay(in: patch, to: image)
            try host.checkIsolation()
            var pixels: [DrawingPixel] = []
            for y in 0..<side {
                for x in 0..<side {
                    guard let color = image.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else {
                        throw AppKitTestError(.rejected, "A sampled pixel could not be read in sRGB.")
                    }
                    pixels.append(
                        DrawingPixel(
                            red: color.redComponent, green: color.greenComponent,
                            blue: color.blueComponent, alpha: color.alphaComponent))
                }
            }
            try confirm()
            return pixels
        }
    }
}

@MainActor
private struct DrawingArea: Equatable {
    let parent: ObjectIdentifier?
    let frame: NSRect
    let clip: NSRect
    let backing: NSRect
    let flipped: Bool

    init(_ view: NSView, in root: NSView) {
        parent = view.superview.map(ObjectIdentifier.init)
        frame = view.convert(view.bounds, to: root)
        let visible = view.visibleRect.intersection(view.bounds)
        clip = visible.isEmpty ? .zero : view.convert(visible, to: root).intersection(root.bounds)
        backing = root.convertToBacking(frame)
        flipped = root.isFlipped
    }

    func patch(at position: NSPoint, radius: Int, in root: NSView) throws -> NSRect {
        let side = CGFloat(radius * 2 + 1)
        let x = floor(backing.minX + position.x * backing.width) - CGFloat(radius)
        let offset = position.y * backing.height
        // convertToBacking already accounts for flipped coordinates.
        // The topmost pixel is one backing unit below the upper edge.
        let y = ceil(backing.maxY - offset) - 1
        let pixels = NSRect(x: x, y: y - CGFloat(radius), width: side, height: side)
        guard x.isFinite, y.isFinite, backing.contains(pixels) else {
            throw AppKitTestError(.notHittable, "The pixel patch extends outside the element.")
        }
        let rect = root.convertFromBacking(pixels)
        guard !rect.isEmpty, clip.contains(rect) else {
            throw AppKitTestError(.notHittable, "The pixel patch is clipped.")
        }
        return rect
    }
}
