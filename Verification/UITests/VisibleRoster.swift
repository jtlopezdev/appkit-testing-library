import XCTest

extension VisibleDriver {
    @MainActor
    func exerciseRoster(_ fault: Fault, in window: XCUIElement, app: XCUIApplication) throws -> Run {
        func button(_ name: String) -> XCUIElementQuery {
            window.buttons.matching(NSPredicate(format: "label == %@", name))
        }
        func label(_ name: String) -> String? {
            let query = window.staticTexts.matching(NSPredicate(format: "identifier == %@", name))
            XCTAssertEqual(query.count, 1, window.debugDescription)
            return query.element.value as? String
        }
        var run = Run(fault: fault)
        func observe(_ step: String) {
            XCTAssertEqual(app.state, .runningForeground)
            run.record(step + ".roster", label("members"))
            run.record(step + ".status", label("status"))
            run.record(step + ".visits", label("visits"))
            run.record(step + ".input", label("input"))
            run.record(step + ".counts", label("counts"))
        }
        let ari = button("Ari")
        let bo = button("Bo")
        let tuesday = button("Tue")
        let wednesday = button("Wed")
        let thursday = button("Thu")
        let submit = button("Publish roster")
        for query in [ari, bo, tuesday, wednesday, thursday, submit] {
            XCTAssertEqual(query.count, 1, window.debugDescription)
        }
        run.record("ari.count", String(ari.count))
        run.record("bo.count", String(bo.count))
        run.record("tue.count", String(tuesday.count))
        run.record("wed.count", String(wednesday.count))
        run.record("thu.count", String(thursday.count))
        run.record("publish.count", String(submit.count))
        run.record("roster.before", label("receipt"))
        observe("initial")

        XCTAssertTrue(ari.element.isHittable && wednesday.element.isHittable)
        XCUIElement.perform(withKeyModifiers: .option) {
            ari.element.click(forDuration: 0.25, thenDragTo: wednesday.element)
        }
        observe("add")
        XCTAssertTrue(bo.element.isHittable && thursday.element.isHittable)
        bo.element.click(forDuration: 0.25, thenDragTo: thursday.element)
        observe("locked")
        XCTAssertTrue(bo.element.isHittable && tuesday.element.isHittable)
        bo.element.click(forDuration: 0.25, thenDragTo: tuesday.element)
        observe("assign")
        XCTAssertTrue(submit.element.isHittable)
        submit.element.click()
        XCTAssertEqual(app.state, .runningForeground)
        run.record("roster.receipt", label("receipt"))
        run.record("roster.after", label("members"))
        run.windowMouseDowns = label("downs")
        run.mouseDowns = label("pointer")
        return run
    }
}
