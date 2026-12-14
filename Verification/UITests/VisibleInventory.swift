import XCTest

extension VisibleDriver {
    @MainActor
    func exerciseInventory(_ fault: Fault, in window: XCUIElement, app: XCUIApplication) throws -> Run {
        func named(_ label: String) -> NSPredicate { NSPredicate(format: "label == %@", label) }
        func status(_ id: String) -> String? {
            let entries = window.staticTexts.matching(NSPredicate(format: "identifier == %@", id))
            XCTAssertEqual(entries.count, 1, window.debugDescription)
            return entries.element.value as? String
        }
        let tables = window.tables.matching(named("Parts"))
        let scroll = window.scrollViews.matching(named("Stock viewport")).element
        let ship = window.buttons.matching(named("Ship parts"))
        let table = tables.element
        var run = Run(fault: fault)
        // AppKit continues scrolling after XCUITest considers the app idle. Observe
        // frames only. A lost key must settle on the wrong rows and remain visible.
        func rows(afterScrolling step: String?) throws -> [any XCUIElementSnapshot] {
            var rows = try elements(in: table.snapshot(), of: .tableRow)
            guard let step else { return rows }
            let start = ContinuousClock.now
            var lastMotion = start
            var equalReads = 1
            var offsets = [try XCTUnwrap(rows.first).frame.minY]
            while start.duration(to: .now) < .seconds(3) {
                let next = try elements(in: table.snapshot(), of: .tableRow)
                offsets.append(try XCTUnwrap(next.first).frame.minY)
                if rows.map(\.frame) == next.map(\.frame) {
                    equalReads += 1
                    if equalReads >= 3, lastMotion.duration(to: .now) >= .milliseconds(250) {
                        print("Viewport \(fault) \(step) \(start.duration(to: .now)) first row y \(offsets)")
                        return next
                    }
                } else {
                    equalReads = 1
                    lastMotion = .now
                }
                rows = next
            }
            XCTFail("Viewport still moving after \(step), first row y \(offsets)")
            return rows
        }
        func observe(_ key: String, includeViewport: Bool = false) throws {
            XCTAssertEqual(app.state, .runningForeground)
            let rows = try rows(afterScrolling: key == "end" || key == "home" ? key : nil)
            let bounds = scroll.frame
            let selected = rows.indices.filter { rows[$0].isSelected }
            var visibleIDs: [String] = []
            var records: [String] = []
            for row in rows where !row.frame.isEmpty && bounds.contains(row.frame) {
                let fields = try elements(in: row, of: .staticText).map { try XCTUnwrap($0.value as? String) }
                XCTAssertEqual(fields.count, 3, table.debugDescription)
                visibleIDs.append(try XCTUnwrap(fields.first))
                if row.isSelected { records.append(fields.joined(separator: " ")) }
            }
            run.record("\(key).rows", String(rows.count))
            run.record("\(key).selection", selected.map(String.init).joined(separator: ","))
            run.record("\(key).visibleSelection", records.isEmpty ? "none" : records.joined(separator: " | "))
            run.record("\(key).badge", status("badge"))
            if includeViewport { run.record("\(key).viewport", visibleIDs.joined(separator: " ")) }
        }
        run.record("inventory.count", String(tables.count))
        run.record("ship.count", String(ship.count))
        run.record("ship.before", status("receipt"))
        let first = table.tableRows.element(boundBy: 0)
        XCTAssertTrue(first.isHittable)
        first.click()
        try observe("start", includeViewport: true)
        app.typeKey(.end, modifierFlags: [])
        try observe("end", includeViewport: true)
        app.typeKey(.home, modifierFlags: [])
        try observe("home", includeViewport: true)
        app.typeText("z")
        try observe("typed")
        app.typeKey(.downArrow, modifierFlags: .shift)
        try observe("range")
        app.typeKey(.downArrow, modifierFlags: .shift)
        try observe("extended")
        app.typeKey(.upArrow, modifierFlags: .shift)
        try observe("contracted")
        XCTAssertTrue(ship.element.isHittable)
        ship.element.click()
        run.record("ship.receipt", status("receipt"))
        try observe("after")
        run.mouseDowns = status("pointer")
        XCTAssertEqual(app.state, .runningForeground)
        return run
    }
}
