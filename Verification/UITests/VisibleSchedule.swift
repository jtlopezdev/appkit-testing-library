import XCTest

extension VisibleDriver {
    @MainActor
    func exerciseSchedule(_ fault: Fault, in window: XCUIElement, app: XCUIApplication) throws -> Run {
        func labeled(_ value: String) -> NSPredicate { NSPredicate(format: "label == %@", value) }
        func titled(_ value: String) -> NSPredicate { NSPredicate(format: "title == %@", value) }
        func text(_ id: String) -> String? {
            let matches = window.staticTexts.matching(NSPredicate(format: "identifier == %@", id))
            XCTAssertEqual(matches.count, 1, window.debugDescription)
            return matches.element.value as? String
        }
        let daily = window.radioButtons.matching(titled("Daily"))
        let weekly = window.radioButtons.matching(titled("Weekly"))
        let notify = window.checkBoxes.matching(titled("Notifications"))
        let apply = window.buttons.matching(labeled("Apply"))
        let copies = window.steppers.matching(labeled("Copies"))
        let audience = window.radioGroups.matching(labeled("Audience"))
        for query in [daily, weekly, notify, apply, copies, audience] {
            XCTAssertEqual(query.count, 1, window.debugDescription)
        }
        // AppKit exposes the segment captions as labels, unlike the native
        // titles of the separate Daily and Weekly radio buttons.
        let mine = audience.element.radioButtons.matching(labeled("Mine"))
        let team = audience.element.radioButtons.matching(labeled("Team"))
        XCTAssertEqual(mine.count, 1, window.debugDescription)
        XCTAssertEqual(team.count, 1, window.debugDescription)

        var run = Run(fault: fault)
        run.record("schedule.ready", text("receipt"))
        run.record("daily.count", String(daily.count))
        run.record("weekly.count", String(weekly.count))
        run.record("notify.count", String(notify.count))
        run.record("apply.count", String(apply.count))
        run.record("copies.count", String(copies.count))
        run.record("audience.count", String(audience.count))
        let stepper = copies.element
        XCTAssertEqual(stepper.incrementArrows.count, 1, window.debugDescription)
        XCTAssertEqual(stepper.decrementArrows.count, 1, window.debugDescription)
        let up = stepper.incrementArrows.element
        let down = stepper.decrementArrows.element
        run.record("copies.enabled", String(stepper.isEnabled))
        run.record("up.enabled", String(up.isEnabled))
        run.record("down.enabled", String(down.isEnabled))
        run.record("copies.value", number(copies.element))
        run.record("mine.value", number(mine.element))
        run.record("team.value", number(team.element))
        run.record("initial.daily", number(daily.element))
        run.record("initial.weekly", number(weekly.element))
        run.record("initial.notify", number(notify.element))
        run.record("initial.changes", text("changes"))
        XCTAssertTrue(weekly.element.isHittable)
        weekly.element.click()
        run.record("weekly.daily", number(daily.element))
        run.record("weekly.weekly", number(weekly.element))
        run.record("weekly.change", text("changes"))
        for step in ["first", "second", "third"] {
            XCTAssertEqual(app.state, .runningForeground)
            XCTAssertTrue(notify.element.isHittable)
            notify.element.click()
            run.record(step + ".notify", number(notify.element))
            run.record(step + ".change", text("changes"))
        }
        run.record("before.apply", text("receipt"))
        XCTAssertTrue(apply.element.isHittable)
        apply.element.click()
        run.record("schedule.receipt", text("receipt"))
        run.mouseDowns = text("pointer")

        if fault == .scheduleHealthy {
            // XCUITest reported a non-hittable parent with two hittable arrow
            // regions. Preserve all three observations and check each point.
            var controls = [
                Check("stepper.hittable", String(stepper.isHittable)),
                Check("up.hittable", String(up.isHittable)), Check("down.hittable", String(down.isHittable)),
            ]
            func click(_ arrow: XCUIElement, y: CGFloat) {
                XCTAssertEqual(app.state, .runningForeground)
                XCTAssertTrue(stepper.isEnabled)
                XCTAssertTrue(arrow.isHittable)
                let point = stepper.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: y))
                XCTAssertTrue(arrow.frame.contains(point.screenPoint))
                point.click()
            }
            click(up, y: 0.25)
            controls.append(Check("copies.afterUp", number(stepper)))
            controls.append(Check("effect.afterUp", text("effects")))
            controls.append(Check("pointer.afterUp", text("nativeMouse")))
            click(down, y: 0.75)
            controls.append(Check("copies.afterDown", number(stepper)))
            controls.append(Check("effect.afterDown", text("effects")))
            controls.append(Check("pointer.afterDown", text("nativeMouse")))
            XCTAssertTrue(team.element.isHittable)
            team.element.click()
            controls.append(Check("mine", number(mine.element)))
            controls.append(Check("team", number(team.element)))
            controls.append(Check("effect.afterTeam", text("effects")))
            controls.append(Check("pointer.afterTeam", text("nativeMouse")))
            run.nativeControls = controls
        }
        XCTAssertEqual(app.state, .runningForeground)
        return run
    }
}
