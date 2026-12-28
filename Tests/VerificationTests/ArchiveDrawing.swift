import AppKit
import AppKitTesting

/// Inspect only the reference pane. No screen capture, window ordering or
/// image export. An offscreen repaint cannot tell us if a redraw was scheduled.
@MainActor
final class ArchiveDrawing {
    private(set) var samples: [ArchiveSample] = []

    func observe(_ step: String, fault: Fault, in host: AppKitHost, window: NSWindow) throws {
        let action = try host.byRole(.button, identifier: "archiveAction").exactlyOne()
        let frame = try action.geometry.frame
        guard let root = window.contentView, root.bounds.contains(frame), !frame.isEmpty,
            let image = root.bitmapImageRepForCachingDisplay(in: frame)
        else { throw Discrepancy("Missing archive drawing area at \(step).") }
        // Drawing the button alone would ignore non-interactive covers.
        root.cacheDisplay(in: frame, to: image)
        try host.checkIsolation()
        guard try action.geometry.frame == frame, window.contentView === root else {
            throw Discrepancy("Archive geometry changed while drawing at \(step).")
        }
        let reference = try Self.classify(image)
        // Independently draw just the patch via the public API. A full
        // frame and a small dirty rect can expose different drawing bugs.
        let pixels = try action.sampleDrawing(at: NSPoint(x: 0.1, y: 0.5), radius: 2)
        let fill = try Self.classify(pixels)
        guard fill == reference, try action.geometry.frame == frame else {
            throw Discrepancy("The pixel patch disagrees with the full archive frame at \(step).")
        }
        samples.append(ArchiveSample(fault: fault, step: step, fill: fill))
    }

    private static func classify(_ pixels: [Element.DrawingPixel]) throws -> String {
        guard pixels.count == 25, pixels.allSatisfy({ $0.alpha == 1 }) else {
            throw Discrepancy("Expected a complete opaque 5 by 5 patch.")
        }
        if pixels.allSatisfy({ pixel in
            let low = min(pixel.red, pixel.green, pixel.blue)
            return low > 0.75 && max(pixel.red, pixel.green, pixel.blue) - low < 0.1
        }) {
            return "light"
        }
        if pixels.allSatisfy({ $0.blue > 0.5 && $0.blue - $0.red > 0.35 && $0.blue - $0.green > 0.2 }) {
            return "blue"
        }
        throw Discrepancy("The sampled fill was inconsistent or outside the two color categories.")
    }

    // Match the external probe's two color categories at 10% of the width
    // and half the height. Require all 25 samples to be opaque and agree.
    static func classify(_ image: NSBitmapImageRep) throws -> String {
        let x = image.pixelsWide / 10
        let y = image.pixelsHigh / 2
        guard x >= 3, y >= 3 else { throw Discrepancy("Archive drawing is too small.") }
        var light = 0
        var blue = 0
        for column in (x - 2)...(x + 2) {
            for row in (y - 2)...(y + 2) {
                guard let rgb = image.colorAt(x: column, y: row)?.usingColorSpace(.sRGB),
                    rgb.alphaComponent == 1
                else { throw Discrepancy("Missing or transparent archive sample.") }
                let r = rgb.redComponent
                let g = rgb.greenComponent
                let b = rgb.blueComponent
                if min(r, g, b) > 0.75 && max(r, g, b) - min(r, g, b) < 0.1 { light += 1 }
                if b > 0.5 && b - r > 0.35 && b - g > 0.2 { blue += 1 }
            }
        }
        if light == 25 { return "light" }
        if blue == 25 { return "blue" }
        throw Discrepancy("Unexpected archive fill (\(light) light, \(blue) blue).")
    }
}
