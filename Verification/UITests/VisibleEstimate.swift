import XCTest

extension VisibleDriver {
    @MainActor
    func exerciseEstimate(_ fault: Fault, in window: XCUIElement, app: XCUIApplication) throws -> Run {
        func status(_ id: String) -> String? {
            let matches = window.staticTexts.matching(NSPredicate(format: "identifier == %@", id))
            XCTAssertEqual(matches.count, 1, window.debugDescription)
            return matches.element.value as? String
        }
        let prices = window.textFields.matching(NSPredicate(format: "label == 'Base'"))
        let fees = window.textFields.matching(NSPredicate(format: "label == 'Fee'"))
        var run = Run(fault: fault)
        run.record("base.count", String(prices.count))
        run.record("fee.count", String(fees.count))
        let base = prices.element
        let fee = fees.element
        run.record("base.initial", base.value as? String)
        run.record("fee.initial", fee.value as? String)
        run.record("initial.cents", status("amounts"))
        run.record("initial.total", status("total"))
        XCTAssertTrue(base.isHittable)
        base.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).click()
        run.record("base.caret", status("position"))
        app.typeKey("a", modifierFlags: .command)
        run.record("base.selection", status("position"))
        func enter(_ key: String, _ step: String, _ field: XCUIElement) {
            XCTAssertEqual(app.state, .runningForeground)
            app.typeText(key)
            run.record(step + ".text", field.value as? String)
            run.record(step + ".position", status("position"))
            run.record(step + ".cents", status("amounts"))
        }
        enter("2", "base.first", base)
        enter("5", "base.second", base)
        enter("0", "base.third", base)
        enter("0", "base.whole", base)
        enter(".", "base.point", base)
        enter("9", "base.tenths", base)
        enter("0", "base.complete", base)
        app.typeKey(.tab, modifierFlags: [])
        run.record("base.committed", base.value as? String)
        run.record("tab.cents", status("amounts"))
        run.record("tab.total", status("total"))
        run.record("fee.selection", status("position"))
        enter("1", "fee.first", fee)
        enter("2", "fee.whole", fee)
        enter(",", "fee.point", fee)
        enter("7", "fee.tenths", fee)
        enter("5", "fee.complete", fee)
        app.typeKey(.tab, modifierFlags: .shift)
        run.record("fee.committed", fee.value as? String)
        run.record("back.selection", status("position"))
        run.record("back.cents", status("amounts"))
        run.record("back.total", status("total"))
        run.record("estimate.before", status("receipt"))
        let create = window.buttons.matching(NSPredicate(format: "label == 'Create estimate'")).element
        XCTAssertTrue(create.isHittable)
        create.click()
        run.record("estimate.receipt", status("receipt"))
        run.mouseDowns = status("pointer")
        XCTAssertEqual(app.state, .runningForeground)
        return run
    }
}
