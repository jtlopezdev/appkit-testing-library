import XCTest

extension VisibleDriver {
    @MainActor
    func exerciseArchive(_ fault: Fault, in window: XCUIElement, app: XCUIApplication) throws -> Run {
        let archives = window.buttons.matching(NSPredicate(format: "label == %@", "Archive invoice"))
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
        func observe(_ step: String) {
            XCTAssertEqual(app.state, .runningForeground)
            run.record(step + ".status", text("status"))
            run.record(step + ".phase", text("phase"))
            run.record(step + ".state", text("highlight"))
            run.record(step + ".route", text("delivery"))
            run.record(step + ".undo", text("undoRoute"))
        }

        run.record("archive.ready", text("record"))
        run.record("archive.count", String(archives.count))
        run.record("undo.count", String(undos.count))
        observe("initial")
        XCTAssertTrue(archive.isHittable)
        XCTAssertTrue(undo.isHittable)
        archive.click(forDuration: 0.25, thenDragTo: undo)
        observe("outside")
        XCTAssertTrue(archive.isHittable)
        archive.click()
        observe("click")
        XCTAssertTrue(archive.isHittable)
        let start = archive.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let end = archive.coordinate(withNormalizedOffset: CGVector(dx: 0.75, dy: 0.5))
        start.click(forDuration: 0.25, thenDragTo: end)
        observe("inside")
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
