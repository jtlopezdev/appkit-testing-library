// SPDX-FileCopyrightText: 2026 AppKitTesting contributors
// SPDX-License-Identifier: MPL-2.0

import AppKit
import AppKitTesting
import Testing

extension ButtonTrackingTests {
    @Test(arguments: [false, true], [false, true])
    func aTrackingAreaCannotExtendPastTheClip(onCell: Bool, clipped: Bool) throws {
        let panel = TrackingPanel()
        let cell = TrackingCell(textCell: "Apply")
        let button = makeButton(in: panel, cell: cell, origin: .zero)
        cell.test = { _ in true }
        let row = WideHitRow(frame: NSRect(x: 20, y: 16, width: clipped ? 56 : 80, height: 24))
        row.clipsToBounds = true
        panel.addSubview(row)
        row.addSubview(button)
        let host = try AppKitHost(panel)
        defer { host.close() }
        let window = try #require(panel.window)
        let parent = try #require(panel.superview)
        let center = NSPoint(x: 50, y: 12)
        let activation = NSPoint(x: 66, y: 12)
        let location = button.convert(activation, to: nil)
        let screen = window.convertToScreen(NSRect(origin: location, size: .zero)).origin
        if onCell {
            cell.activation = screen
        } else {
            button.activation = screen
        }

        let item = try host.byRole(.button, name: "Apply").exactlyOne()
        try #require(button.visibleRect.contains(center))
        try #require(button.visibleRect.contains(activation) != clipped)
        for point in [center, activation] {
            try #require(panel.hitTest(button.convert(point, to: parent)) === button)
        }
        let geometry = try item.geometry
        #expect(geometry.visibleRect.contains(button.convert(activation, to: panel)) != clipped)
        #expect(geometry.centerHit == (clipped ? .missed : .target))
        if clipped {
            expectFailure(.notHittable) { try item.press(requiringCenterHit: true) }
            #expect(cellCount(cell.points, at: location) == 0)
            #expect(panel.actions == 0)
        } else {
            try item.press(requiringCenterHit: true)
            #expect(cellCount(cell.points, at: location) > 0)
            #expect(panel.actions == 1)
        }
        try host.checkIsolation()
    }
}

// A custom row routes clicks across the whole button even when only the
// leading part is drawn. Its hit test alone cannot establish visibility.
private final class WideHitRow: NSView {
    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let button = subviews.first,
            button.bounds.contains(button.convert(point, from: superview))
        else { return nil }
        return button
    }
}
