import XCTest

extension VisibleDriver {
    /// External observations only. Snapshot one table at each checkpoint so
    /// every row, label and selection belongs to the same accessibility read.
    @MainActor
    func exercisePicker(_ fault: Fault, in window: XCUIElement, app: XCUIApplication) throws -> Run {
        func labeled(_ text: String) -> NSPredicate { NSPredicate(format: "label == %@", text) }
        func feedback(_ identifier: String) -> String? {
            let query = window.staticTexts.matching(NSPredicate(format: "identifier == %@", identifier))
            XCTAssertEqual(query.count, 1, window.debugDescription)
            return query.element.value as? String
        }
        let inputs = window.searchFields.matching(labeled("Filter spaces"))
        let tables = window.tables.matching(labeled("Spaces"))
        let groups = window.groups.matching(labeled("Space actions"))
        let allOpen = window.buttons.matching(labeled("Open space"))
        XCTAssertEqual(groups.count, 1, window.debugDescription)
        let buttons = groups.element.buttons.matching(labeled("Open space"))
        XCTAssertTrue(
            inputs.element.exists || inputs.element.waitForExistence(timeout: 3), window.debugDescription)
        XCTAssertEqual(inputs.count, 1, window.debugDescription)
        XCTAssertEqual(tables.count, 1, window.debugDescription)
        XCTAssertEqual(buttons.count, 1, window.debugDescription)
        let input = inputs.element
        let table = tables.element
        let open = buttons.element
        var run = Run(fault: fault)
        func rows() throws -> [any XCUIElementSnapshot] {
            try elements(in: table.snapshot(), of: .tableRow)
        }
        func selection(_ rows: [any XCUIElementSnapshot]) -> String {
            let selected = rows.indices.filter { rows[$0].isSelected }
            return selected.isEmpty ? "none" : selected.map(String.init).joined(separator: ",")
        }
        func observe(_ step: String) throws {
            let current = try rows()
            let visible = try current.map { row in
                let labels = elements(in: row, of: .staticText)
                XCTAssertEqual(labels.count, 2, table.debugDescription)
                return try labels.map { label in
                    try XCTUnwrap(label.value as? String)
                }.joined(separator: " | ")
            }
            run.record(step + ".filter", input.value as? String)
            run.record(step + ".rows", String(current.count))
            run.record(step + ".selection", selection(current))
            run.record(step + ".text", visible.joined(separator: ", "))
            run.record(step + ".status", feedback("status"))
        }

        run.record("picker.ready", feedback("opened"))
        run.record("search.count", String(inputs.count))
        run.record("table.count", String(tables.count))
        run.record("actions.count", String(groups.count))
        run.record("open.globalCount", String(allOpen.count))
        run.record("open.count", String(buttons.count))
        try observe("initial")
        XCTAssertTrue(input.isHittable)
        input.click()
        XCTAssertEqual(app.state, .runningForeground)
        app.typeText("xx")
        try observe("empty")
        run.record("empty.beforeReturn", feedback("opened"))
        app.typeKey(.return, modifierFlags: [])
        run.record("empty.return", feedback("opened"))
        app.typeKey(.leftArrow, modifierFlags: [.shift])
        app.typeKey(.leftArrow, modifierFlags: [.shift])
        app.typeText("a")
        try observe("edited")
        app.typeKey(.downArrow, modifierFlags: [])
        run.record("firstDown.selection", try selection(rows()))
        app.typeKey(.downArrow, modifierFlags: [])
        run.record("secondDown.selection", try selection(rows()))
        app.typeText("t")
        try observe("narrowed")
        run.record("narrowed.beforeReturn", feedback("opened"))
        app.typeKey(.return, modifierFlags: [])
        run.record("return.outcome", feedback("opened"))
        app.typeKey(.upArrow, modifierFlags: [])
        run.record("up.selection", try selection(rows()))
        run.record("up.outcome", feedback("opened"))
        XCTAssertTrue(open.isHittable)
        open.click()
        run.record("press.outcome", feedback("opened"))
        run.record("press.selection", try selection(rows()))
        run.mouseDowns = feedback("pointer")

        let probe = groups.element.buttons.matching(labeled("Clear selection"))
        XCTAssertLessThanOrEqual(probe.count, 1)
        if probe.count == 1 {
            XCTAssertEqual(feedback("clearPointer"), "0")
            XCTAssertTrue(probe.element.isHittable)
            probe.element.click()
            run.boundarySelection = try selection(rows())
            run.boundaryMouseDowns = feedback("clearPointer")
            run.boundaryOutcome = feedback("opened")
        }
        return run
    }

    @MainActor
    private func elements(
        in root: any XCUIElementSnapshot, of type: XCUIElement.ElementType
    ) -> [any XCUIElementSnapshot] {
        if root.elementType == type { return [root] }
        return root.children.flatMap { elements(in: $0, of: type) }
    }
}
