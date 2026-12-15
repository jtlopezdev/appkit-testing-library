import XCTest

extension VisibleDriver {
    @MainActor
    func exerciseGallery(_ fault: Fault, in window: XCUIElement, app: XCUIApplication) throws -> Run {
        func buttons(_ name: String) -> XCUIElementQuery {
            window.buttons.matching(NSPredicate(format: "label == %@", name))
        }
        func text(_ identifier: String) -> String? {
            let matches = window.staticTexts.matching(NSPredicate(format: "identifier == %@", identifier))
            XCTAssertEqual(matches.count, 1, window.debugDescription)
            return matches.element.value as? String
        }
        var run = Run(fault: fault)
        func observe(_ step: String) {
            XCTAssertEqual(app.state, .runningForeground)
            run.record(step + ".selection", text("selection"))
            run.record(step + ".preview", text("preview"))
            run.record(step + ".open", text("open"))
            run.record(step + ".comparison", text("comparison"))
            run.record(step + ".events", text("events"))
            run.record(step + ".counts", text("counts"))
        }
        let a = buttons("Frame A")
        let b = buttons("Frame B")
        let c = buttons("Frame C")
        let d = buttons("Frame D")
        for items in [a, b, c, d] { XCTAssertEqual(items.count, 1, window.debugDescription) }
        run.record("a.count", String(a.count))
        run.record("b.count", String(b.count))
        run.record("c.count", String(c.count))
        run.record("d.count", String(d.count))
        observe("initial")
        XCTAssertTrue(a.element.isHittable)
        a.element.click()
        observe("single")
        XCTAssertTrue(c.element.isHittable)
        XCUIElement.perform(withKeyModifiers: .shift) { c.element.click() }
        observe("range")
        XCTAssertTrue(b.element.isHittable)
        XCUIElement.perform(withKeyModifiers: .command) { b.element.click() }
        observe("toggle")
        XCTAssertTrue(d.element.isHittable)
        XCUIElement.perform(withKeyModifiers: .option) { d.element.click() }
        observe("option")
        XCTAssertTrue(c.element.isHittable)
        c.element.doubleClick()
        observe("double")
        XCTAssertTrue(b.element.isHittable)
        XCUIElement.perform(withKeyModifiers: [.option, .shift]) { b.element.doubleClick() }
        observe("compare")
        run.windowMouseDowns = text("windowDowns")
        run.record("windows.mouse", text("inputWindows"))
        return run
    }
}
