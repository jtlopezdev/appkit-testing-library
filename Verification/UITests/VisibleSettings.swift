import XCTest

extension VisibleDriver {
    @MainActor
    func number(_ item: XCUIElement) -> String? {
        guard let value = item.value else { return nil }
        if let numeric = value as? NSNumber, Double(numeric.intValue) == numeric.doubleValue {
            return String(numeric.intValue)
        }
        return String(describing: value)
    }

    @MainActor
    func exerciseSettings(_ fault: Fault, in window: XCUIElement, app: XCUIApplication) throws -> Run {
        func labeled(_ text: String) -> NSPredicate { NSPredicate(format: "label == %@", text) }
        func status(_ identifier: String) -> XCUIElement {
            let matches = window.staticTexts.matching(NSPredicate(format: "identifier == %@", identifier))
            XCTAssertEqual(matches.count, 1, window.debugDescription)
            return matches.element
        }
        let switches = window.switches.matching(labeled("Alerts"))
        let levels = window.sliders.matching(labeled("Volume"))
        let previews = window.buttons.matching(labeled("Preview sound"))
        let warnings = window.staticTexts.matching(NSPredicate(format: "value == %@", "Preview unavailable"))
        XCTAssertEqual(switches.count, 1, window.debugDescription)
        XCTAssertEqual(levels.count, 1, window.debugDescription)
        XCTAssertEqual(previews.count, 1, window.debugDescription)
        let alerts = switches.element
        let level = levels.element
        let preview = previews.element
        var run = Run(fault: fault)
        run.record("settings.ready", status("result").value as? String)
        run.record("alerts.count", String(switches.count))
        run.record("level.count", String(levels.count))
        run.record("preview.count", String(previews.count))
        run.record("alerts.initial", number(alerts))
        run.record("level.initial", number(level))
        run.record("changes.initial", status("changes").value as? String)
        XCTAssertTrue(alerts.isHittable)
        alerts.click()
        run.record("alerts.after", number(alerts))
        run.record("alerts.effect", status("changes").value as? String)

        XCTAssertEqual(app.state, .runningForeground)
        XCTAssertTrue(level.isHittable)
        level.adjust(toNormalizedSliderPosition: 0.6)
        run.record("level.increased", number(level))
        run.record("level.effect", status("changes").value as? String)
        level.adjust(toNormalizedSliderPosition: 0.5)
        run.record("level.restored", number(level))
        run.record("level.lastEffect", status("changes").value as? String)
        run.record("preview.before", status("result").value as? String)
        run.record("validation.initial", status("validation").value as? String)
        run.record("warning.initial", String(warnings.count))
        run.record("route.initial", status("route").value as? String)

        XCTAssertEqual(app.state, .runningForeground)
        XCTAssertTrue(preview.isHittable)
        preview.doubleClick()
        run.record("preview.outcome", status("result").value as? String)
        let appeared = warnings.firstMatch.waitForExistence(timeout: 0.35)
        run.record("warning.observed", String(appeared))
        let checked = window.staticTexts.matching(
            NSPredicate(format: "identifier == %@ AND value == %@", "validation", "Checked"))
        XCTAssertTrue(checked.firstMatch.waitForExistence(timeout: 3), window.debugDescription)
        run.record("validation.finished", status("validation").value as? String)
        run.record("warning.finalCount", String(warnings.count))
        run.record("preview.final", status("result").value as? String)
        run.previewRoute = status("route").value as? String

        let email = window.checkBoxes.matching(NSPredicate(format: "identifier == %@", "digest"))
        func readEmail(_ stage: String) {
            XCTAssertEqual(app.state, .runningForeground)
            XCTAssertEqual(email.count, 1, window.debugDescription)
            let button = email.element
            run.record("digest.\(stage).title", button.title)
            run.record("digest.\(stage).value", number(button))
            run.record("digest.\(stage).native", status("digestNative").value as? String)
            run.record("digest.\(stage).saved", status("digestSaved").value as? String)
        }
        readEmail("initial")
        XCTAssertTrue(email.element.isHittable)
        email.element.click()
        readEmail("on")
        XCTAssertTrue(email.element.isHittable)
        email.element.click()
        readEmail("off")
        XCTAssertEqual(app.state, .runningForeground)
        return run
    }
}
