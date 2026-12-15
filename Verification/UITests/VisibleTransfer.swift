import XCTest

extension VisibleDriver {
    @MainActor
    func exerciseTransfer(_ fault: Fault, in window: XCUIElement, app: XCUIApplication) throws -> Run {
        func labeled(_ name: String) -> NSPredicate { NSPredicate(format: "label == %@", name) }
        func text(_ id: String) -> String? {
            let matches = window.staticTexts.matching(NSPredicate(format: "identifier == %@", id))
            XCTAssertEqual(matches.count, 1, window.debugDescription)
            return matches.element.value as? String
        }
        let documents = window.tables.matching(labeled("Documents"))
        let folders = window.outlines.matching(labeled("Folders"))
        let buttons = window.buttons.matching(labeled("Queue transfer"))
        XCTAssertEqual(documents.count, 1, window.debugDescription)
        XCTAssertEqual(folders.count, 1, window.debugDescription)
        XCTAssertEqual(buttons.count, 1, window.debugDescription)
        let table = documents.element
        let outline = folders.element
        let queue = buttons.element
        let viewport = window.scrollViews.matching(labeled("Documents viewport"))
        XCTAssertEqual(viewport.count, 1, window.debugDescription)
        let bounds = viewport.element.frame
        var run = Run(fault: fault)

        func rows() throws -> [any XCUIElementSnapshot] {
            try elements(in: table.snapshot(), of: .tableRow)
        }
        func selection(_ rows: [any XCUIElementSnapshot]) -> String {
            rows.indices.filter { rows[$0].isSelected }.map(String.init).joined(separator: ",")
        }
        func title(_ row: any XCUIElementSnapshot) throws -> String {
            let labels = elements(in: row, of: .staticText)
            XCTAssertEqual(labels.count, 1, window.debugDescription)
            return try XCTUnwrap(labels.first?.value as? String)
        }
        func observe(_ step: String) throws {
            XCTAssertEqual(app.state, .runningForeground)
            let current = try rows()
            let selected = current.filter(\.isSelected)
            for row in selected {
                XCTAssertFalse(row.frame.isEmpty)
                XCTAssertGreaterThanOrEqual(row.frame.minY, bounds.minY)
                XCTAssertLessThanOrEqual(row.frame.maxY, bounds.maxY)
            }
            run.record(step + ".selection", selection(current))
            run.record(step + ".names", try selected.map(title).joined(separator: ", "))
            run.record(step + ".feedback", text("selectionCount"))
        }
        func destination(_ step: String) throws {
            XCTAssertEqual(app.state, .runningForeground)
            // During disclosure, XCUIAutomation can see the new rows before
            // their cells expose any text. Poll only for readable rows, never
            // a particular count, label or selection. Do not send another key.
            let clock = ContinuousClock()
            let start = clock.now
            var current = try elements(in: outline.snapshot(), of: .outlineRow)
            var incomplete = 0
            while current.contains(where: { elements(in: $0, of: .staticText).isEmpty }),
                clock.now - start < .seconds(2)
            {
                incomplete += 1
                Thread.sleep(forTimeInterval: 0.01)
                current = try elements(in: outline.snapshot(), of: .outlineRow)
            }
            if incomplete > 0 {
                print("Outline \(step) had \(incomplete) incomplete snapshots in \(clock.now - start).")
            }
            run.record("folders." + step, try current.map(title).joined(separator: ", "))
            run.record("folders." + step + "Selection", selection(current))
            run.record("folders." + step + "Path", text("path"))
        }

        run.record("transfer.ready", text("result"))
        run.record("documents.count", String(documents.count))
        run.record("folders.count", String(folders.count))
        run.record("queue.count", String(buttons.count))
        run.record("documents.rows", String(try rows().count))
        let first = table.tableRows.element(boundBy: 0)
        XCTAssertTrue(first.isHittable)
        first.click()
        try observe("initial")
        for index in 1...7 {
            app.typeKey(.downArrow, modifierFlags: [])
            try observe("down\(index)")
        }
        app.typeKey(.downArrow, modifierFlags: .shift)
        try observe("extend")
        app.typeKey(.downArrow, modifierFlags: .shift)
        try observe("extendAgain")
        app.typeKey(.upArrow, modifierFlags: .shift)
        try observe("contract")
        let parent = outline.outlineRows.element(boundBy: 0)
        XCTAssertTrue(parent.isHittable)
        // Aim inside the single data column. A row can be hittable while
        // its default click lands outside every column and leaves the
        // document table receiving the subsequent arrows.
        parent.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).click()
        try destination("initial")
        app.typeKey(.rightArrow, modifierFlags: [])
        try destination("expanded")
        app.typeKey(.downArrow, modifierFlags: [])
        try destination("chosen")
        run.record("documents.beforeQueue", try selection(rows()))
        run.record("queue.before", text("result"))
        XCTAssertTrue(queue.isHittable)
        queue.click()
        run.record("queue.outcome", text("result"))
        run.record("documents.afterQueue", try selection(rows()))
        run.mouseDowns = text("pointer")
        XCTAssertEqual(app.state, .runningForeground)
        return run
    }
}
