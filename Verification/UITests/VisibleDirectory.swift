import XCTest

extension VisibleDriver {
    @MainActor
    func exerciseDirectory(_ fault: Fault, in window: XCUIElement, app: XCUIApplication) throws -> Run {
        func labeled(_ text: String) -> NSPredicate { NSPredicate(format: "label == %@", text) }
        func label(_ id: String) -> String? {
            let texts = window.staticTexts.matching(NSPredicate(format: "identifier == %@", id))
            XCTAssertEqual(texts.count, 1, window.debugDescription)
            return texts.element.value as? String
        }
        func waitForReplies(_ count: Int) {
            let predicate = NSPredicate(
                format: "identifier == %@ AND value == %@", "completed", String(count))
            let marker = window.staticTexts.matching(predicate).element
            XCTAssertTrue(marker.exists || marker.waitForExistence(timeout: 3), window.debugDescription)
        }
        let search = window.searchFields.matching(labeled("Find contact"))
        let contacts = window.tables.matching(labeled("Contacts"))
        let viewport = window.scrollViews.matching(labeled("Contacts viewport"))
        let preview = window.buttons.matching(labeled("Preview contact"))
        let open = window.buttons.matching(labeled("Open contact"))
        for query in [search, contacts, viewport, preview, open] {
            XCTAssertEqual(query.count, 1, window.debugDescription)
        }
        let table = contacts.element
        let field = search.element
        var run = Run(fault: fault)
        func rows() throws -> [any XCUIElementSnapshot] {
            try elements(in: table.snapshot(), of: .tableRow)
        }
        func selection(_ current: [any XCUIElementSnapshot]) -> String {
            let indexes = current.indices.filter { current[$0].isSelected }
            return indexes.isEmpty ? "none" : indexes.map(String.init).joined(separator: ",")
        }
        func observe(_ step: String) throws {
            XCTAssertEqual(app.state, .runningForeground)
            let current = try rows()
            let bounds = viewport.element.frame
            let names = try current.map { row in
                XCTAssertFalse(row.frame.isEmpty)
                XCTAssertTrue(bounds.contains(row.frame), "\(row.frame) outside \(bounds)")
                let texts = elements(in: row, of: .staticText)
                XCTAssertEqual(texts.count, 2, table.debugDescription)
                return try texts.map { try XCTUnwrap($0.value as? String) }.joined(separator: " | ")
            }
            run.record(step + ".query", field.value as? String)
            run.record(step + ".rows", String(current.count))
            run.record(step + ".names", names.joined(separator: ", "))
            run.record(step + ".selection", selection(current))
            run.record(step + ".status", label("status"))
        }

        run.record("directory.ready", label("opened"))
        run.record("search.count", String(search.count))
        run.record("contacts.count", String(contacts.count))
        run.record("preview.count", String(preview.count))
        run.record("open.count", String(open.count))
        XCTAssertTrue(field.isHittable)
        field.click()
        XCTAssertEqual(app.state, .runningForeground)
        app.typeText("a")
        try observe("pending")
        run.record("pending.requests", label("requests"))
        run.record("pending.delivery", label("delivery"))
        app.typeText("l")
        waitForReplies(1)
        try observe("latest")
        run.record("latest.requests", label("requests"))
        run.record("latest.delivery", label("delivery"))
        let first = table.tableRows.element(boundBy: 0)
        XCTAssertTrue(first.isHittable)
        // The first contact is already selected. Target the account column
        // inside the row before testing Down and the asynchronous reply.
        first.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).click()
        XCTAssertEqual(app.state, .runningForeground)
        app.typeKey(.downArrow, modifierFlags: [])
        try observe("chosen")
        run.record("chosen.preview", label("preview"))
        XCTAssertTrue(preview.element.isHittable)
        preview.element.click()
        waitForReplies(2)
        try observe("late")
        run.record("late.requests", label("requests"))
        run.record("late.delivery", label("delivery"))
        run.record("late.preview", label("preview"))
        run.record("late.outcome", label("opened"))
        XCTAssertTrue(open.element.isHittable)
        open.element.click()
        run.record("contact.open", label("opened"))
        run.record("open.selection", try selection(rows()))
        run.mouseDowns = label("pointer")
        XCTAssertEqual(app.state, .runningForeground)
        return run
    }
}
