// SPDX-FileCopyrightText: 2026 AppKitTesting contributors
// SPDX-License-Identifier: MPL-2.0

import AppKit
import AppKitTesting
import Testing

/// An independent drawing check for the fit estimate. The reference is the
/// same label with ample space. No desktop input or image export.
@MainActor
struct LabelDrawingTests {
    private let expanded = ProcessInfo.processInfo.environment["APPKIT_TESTING_LAYOUT"] == "1"

    @Test func singleLineLabelsMatchTheirRoomyReferenceWhenTheyFit() throws {
        let canvas = LabelCanvas()
        let host = try AppKitHost(canvas, size: NSSize(width: 480, height: 52))
        defer { host.close() }
        try canvas.recordBackground()
        var counts = Comparisons()
        let samples = [
            "Result Ready", "Needs Input", "No matches", "Right pane", "Dialog open",
            "WWWWiii", "Café 🐇", "e\u{301}tiquette", "検索結果", "45.5 MiB",
        ]
        let modes: [NSLineBreakMode] = [
            .byTruncatingTail, .byTruncatingHead, .byTruncatingMiddle, .byClipping,
        ]
        for title in samples.prefix(expanded ? samples.count : 1) {
            for size in expanded ? [CGFloat(11), 13, 17] : [13] {
                let label = NSTextField(labelWithString: title)
                canvas.install(label, size: size)
                defer { label.removeFromSuperview() }
                let status = try host.staticText("Caption")
                for mode in modes.prefix(expanded ? modes.count : 1) {
                    label.lineBreakMode = mode
                    label.frame = NSRect(x: 4, y: 4, width: 440, height: 42)
                    let roomy = try status.textLayout
                    try #require(roomy.fitsWithoutClipping)
                    let reference = try canvas.reference()
                    let w = floor(roomy.intrinsicWidth)
                    try #require(w > 18 && w < 420)
                    let columns = [
                        12, w - 6, w - 3, w - 2, w - 1, w, w + 1, w + 3, w + 4, w + 5, w + 6, w + 7, w + 10,
                    ]
                    for width in columns {
                        label.frame.size.width = width
                        let layout = try status.textLayout
                        let same = try canvas.ink() == reference
                        if width == 12 { #expect(!same && !layout.fits) }
                        if width == w + 10 { #expect(same && layout.fitsWithoutClipping) }
                        counts.check(layout, same: same, label: label)
                    }
                }
            }
        }
        try host.checkIsolation()
        counts.verify("single-line", expected: expanded ? 1560 : 13)
    }

    @Test func wrappedLabelsMatchTheirTallReferenceWhenTheyFit() throws {
        let canvas = LabelCanvas()
        let host = try AppKitHost(canvas, size: NSSize(width: 256, height: 344))
        defer { host.close() }
        try canvas.recordBackground()
        var counts = Comparisons()
        let samples = [
            "Select a result to see more details", "An explicit\nbreak after a long title",
            "Search Café 🐇 for a matching résumé", "結果が見つかりません",
        ]
        let modes: [NSLineBreakMode] = [.byWordWrapping, .byCharWrapping]
        for title in samples.prefix(expanded ? samples.count : 1) {
            for size in expanded ? [CGFloat(11), 17] : [11] {
                let label = NSTextField(wrappingLabelWithString: title)
                canvas.install(label, size: size)
                defer { label.removeFromSuperview() }
                let status = try host.staticText("Caption")
                for mode in modes.prefix(expanded ? modes.count : 1) {
                    label.lineBreakMode = mode
                    for width in expanded ? [CGFloat(72), 124, 224] : [72] {
                        label.maximumNumberOfLines = 0
                        label.frame = NSRect(x: 4, y: 4, width: width, height: 332)
                        let tall = try status.textLayout
                        try #require(tall.fitsWithoutClipping)
                        let reference = try canvas.reference()
                        let h = ceil(tall.requiredHeight)
                        for (height, limit) in [(CGFloat(8), 0), (h, 0), (h + 10, 0), (h + 10, 1)] {
                            label.frame.size.height = height
                            label.maximumNumberOfLines = limit
                            let layout = try status.textLayout
                            let same = try canvas.ink() == reference
                            if height == 8 { #expect(!same && !layout.fits) }
                            if height == h + 10 && limit == 0 { #expect(same && layout.fitsWithoutClipping) }
                            counts.check(layout, same: same, label: label)
                        }
                    }
                }
            }
        }
        try host.checkIsolation()
        counts.verify("wrapped", expected: expanded ? 192 : 4)
    }
}

@MainActor
private struct Comparisons {
    private var checked = 0
    private var fitting = 0
    private var changed = 0
    private var conservative = 0
    private var changedAtIntrinsicWidth = 0

    mutating func check(_ layout: Element.TextLayout, same: Bool, label: NSTextField) {
        checked += 1
        if layout.fitsWithoutClipping { fitting += 1 }
        if !same { changed += 1 }
        if same && !layout.fitsWithoutClipping { conservative += 1 }
        if !same && layout.intrinsicWidth > 0 && layout.frame.width >= layout.intrinsicWidth {
            changedAtIntrinsicWidth += 1
        }
        if layout.fitsWithoutClipping && !same {
            Issue.record(
                "Different drawing for \(label.stringValue.debugDescription) in \(layout.frame) with \(label.lineBreakMode)"
            )
        }
    }

    func verify(_ kind: String, expected: Int) {
        #expect(checked == expected)
        #expect(fitting > 0 && changed > 0)
        print(
            "LAYOUT  \(kind) checked=\(checked) fitting=\(fitting) changed=\(changed) conservative=\(conservative) changedAtOrAboveIntrinsicWidth=\(changedAtIntrinsicWidth)"
        )
    }
}

private final class LabelCanvas: NSView {
    private var background: [Data] = []
    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.white.setFill()
        dirtyRect.fill()
    }

    func install(_ label: NSTextField, size: CGFloat) {
        label.font = .systemFont(ofSize: size, weight: .medium)
        label.textColor = .black
        label.alignment = .left
        label.setAccessibilityLabel("Caption")
        addSubview(label)
    }

    func recordBackground() throws {
        background = try rows()
        let stable = try rows() == background
        try #require(!background.isEmpty && stable)
    }

    func reference() throws -> [Data] {
        let reference = try ink()
        try #require(!reference.isEmpty)
        let stable = try ink() == reference
        try #require(stable)
        return reference
    }

    // Keep every row with ink. This ignores vertical translation and blank
    // space. It cannot establish position, screen redraws or accessibility.
    func ink() throws -> [Data] {
        let rendered = try rows()
        try #require(rendered.count == background.count)
        return zip(rendered, background).compactMap { $0 == $1 ? nil : $0 }
    }

    private func rows() throws -> [Data] {
        try autoreleasepool {
            let image = try #require(bitmapImageRepForCachingDisplay(in: bounds))
            cacheDisplay(in: bounds, to: image)
            let data = try #require(image.bitmapData)
            let stride = image.bytesPerRow
            try #require(!image.isPlanar && image.bitsPerPixel.isMultiple(of: 8))
            let width = image.pixelsWide * (image.bitsPerPixel / 8)
            try #require(width > 0 && stride >= width)
            return withExtendedLifetime(image) {
                (0..<image.pixelsHigh).map { row in
                    Data(bytes: data.advanced(by: row * stride), count: width)
                }
            }
        }
    }
}
