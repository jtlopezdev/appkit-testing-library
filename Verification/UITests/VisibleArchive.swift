import AppKit
import XCTest

extension VisibleDriver {
    /// Capture only the identifiers implicated by Apple's description audit.
    /// Unexpected issues fail XCTest or the independent ordered contract.
    @MainActor
    private func missingDescriptions(in app: XCUIApplication) throws -> String {
        var identifiers: [String] = []
        try app.performAccessibilityAudit(for: .sufficientElementDescription) { issue in
            guard issue.auditType == .sufficientElementDescription,
                let id = issue.element?.identifier, !id.isEmpty
            else { return false }
            identifiers.append(id)
            return true
        }
        return identifiers.sorted().joined(separator: ",")
    }

    /// Inspect only a 5×5 patch inside the reference button. Avoid its border,
    /// caption and center pointer position. Never attach a screenshot.
    @MainActor
    private func fill(of button: XCUIElement) throws -> String {
        let image = try XCTUnwrap(NSBitmapImageRep(data: button.screenshot().pngRepresentation))
        let x = image.pixelsWide / 10
        let y = image.pixelsHigh / 2
        guard x >= 3, y >= 3 else { return "empty" }
        var light = 0
        var blue = 0
        for i in (x - 2)...(x + 2) {
            for j in (y - 2)...(y + 2) {
                let rgb = try XCTUnwrap(image.colorAt(x: i, y: j)?.usingColorSpace(.sRGB))
                let r = rgb.redComponent
                let g = rgb.greenComponent
                let b = rgb.blueComponent
                if min(r, g, b) > 0.75, max(r, g, b) - min(r, g, b) < 0.1 { light += 1 }
                if b > 0.5, b - r > 0.35, b - g > 0.2 { blue += 1 }
            }
        }
        if light == 25 { return "light" }
        if blue == 25 { return "blue" }
        return "ambiguous (\(light) light, \(blue) blue)"
    }

    @MainActor
    func exerciseArchive(_ fault: Fault, in window: XCUIElement, app: XCUIApplication) throws -> Run {
        let archives = window.buttons.matching(NSPredicate(format: "label == %@", "Archive invoice"))
        let identified = window.buttons.matching(NSPredicate(format: "identifier == %@", "archiveAction"))
        let undos = window.buttons.matching(NSPredicate(format: "label == %@", "Undo archive"))
        XCTAssertEqual(archives.count, 1, window.debugDescription)
        XCTAssertEqual(undos.count, 1, window.debugDescription)
        let archive = archives.element
        let undo = undos.element
        func text(_ id: String) -> String? {
            let matches = window.staticTexts.matching(NSPredicate(format: "identifier == %@", id))
            XCTAssertEqual(matches.count, 1, window.debugDescription)
            return matches.element.value as? String
        }
        var run = Run(fault: fault)
        var colors: [String] = []
        func observe(_ step: String) throws {
            XCTAssertEqual(app.state, .runningForeground)
            run.record(step + ".status", text("status"))
            run.record(step + ".phase", text("phase"))
            run.record(step + ".state", text("highlight"))
            run.record(step + ".route", text("delivery"))
            run.record(step + ".undo", text("undoRoute"))
            // Observe the same identified button even if it loses its name
            // on release. All pointer actions still require the named button.
            XCTAssertEqual(identified.count, 1, window.debugDescription)
            colors.append(try fill(of: identified.element))
        }

        run.record("archive.ready", text("record"))
        run.record("archive.count", String(archives.count))
        run.record("undo.count", String(undos.count))
        run.record("names.initial", try missingDescriptions(in: app))
        try observe("initial")
        XCTAssertTrue(archive.isHittable)
        XCTAssertTrue(undo.isHittable)
        archive.click(forDuration: 0.25, thenDragTo: undo)
        try observe("outside")
        XCTAssertTrue(archive.isHittable)
        archive.click()
        try observe("click")
        XCTAssertTrue(archive.isHittable)
        let start = archive.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let end = archive.coordinate(withNormalizedOffset: CGVector(dx: 0.75, dy: 0.5))
        start.click(forDuration: 0.25, thenDragTo: end)
        try observe("inside")
        run.record("archive.finalCount", String(archives.count))
        run.record("archive.identifierCount", String(identified.count))
        run.record("names.after", try missingDescriptions(in: app))
        run.visibleFill = colors
        run.windowMouseDowns = text("windowDowns")
        if fault == .archiveHealthy {
            XCTAssertTrue(undo.isHittable)
            undo.click()
            run.undo = UndoProbe(route: text("undoRoute"), result: text("status"))
        }
        XCTAssertEqual(app.state, .runningForeground)
        return run
    }
}
