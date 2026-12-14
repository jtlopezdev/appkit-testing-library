import XCTest

extension VisibleDriver {
    @MainActor
    func exerciseLabel(_ fault: Fault, in window: XCUIElement, app: XCUIApplication) throws -> Run {
        func named(_ label: String) -> NSPredicate { NSPredicate(format: "label == %@", label) }
        func status(_ id: String) -> String? {
            let query = window.staticTexts.matching(NSPredicate(format: "identifier == %@", id))
            XCTAssertEqual(query.count, 1, window.debugDescription)
            return query.element.value as? String
        }
        func clickCenter(_ element: XCUIElement) {
            XCTAssertEqual(app.state, .runningForeground)
            XCTAssertTrue(element.isHittable)
            element.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).click()
        }
        var run = Run(fault: fault)
        for (key, label, input) in [
            ("sender", "Sender", "x"), ("route", "Route", "x"),
            ("unit", "Unit", "2"), ("code", "Code", "-"),
        ] {
            let matches = window.textFields.matching(named(label))
            run.record("\(key).count", String(matches.count))
            let field = matches.element
            run.record("\(key).initial", field.value as? String)
            clickCenter(field)
            run.record("\(key).caret", status("position"))
            app.typeText(input)
            run.record("\(key).edited", field.value as? String)
            run.record("\(key).after", status("position"))
            run.record("\(key).changes", status("edits"))
        }
        run.record("unit.preview", status("preview"))
        let notes = window.textViews.matching(named("Note"))
        run.record("note.count", String(notes.count))
        let note = notes.element
        run.record("note.initial", note.value as? String)
        clickCenter(note)
        run.record("note.caret", status("position"))
        app.typeText("!")
        run.record("note.edited", note.value as? String)
        run.record("note.after", status("position"))
        run.record("note.changes", status("noteEdits"))
        app.typeKey("a", modifierFlags: .command)
        var route = [Check("delivery", "Command-A")]
        run.record("note.selection", status("position"))
        run.record("note.commands", status("commands"))
        app.typeText("ok")
        run.record("note.replaced", note.value as? String)
        run.record("note.end", status("position"))
        run.record("note.total", status("noteEdits"))
        run.record("label.before", status("receipt"))
        let create = window.buttons.matching(named("Create label")).element
        XCTAssertTrue(create.isHittable)
        create.click()
        run.record("label.receipt", status("receipt"))
        run.mouseDowns = status("pointer")
        run.windowMouseDowns = status("windowDowns")
        if fault == .labelHealthy {
            let sender = window.textFields.matching(named("Sender")).element
            clickCenter(sender)
            route.append(Check("sender.overrides", status("overrides")))
            route.append(Check("sender.position", status("position")))
            app.typeText("q")
            route.append(Check("sender.insert", sender.value as? String))
            app.typeKey("a", modifierFlags: .command)
            route.append(Check("sender.intercepts", status("intercepts")))
            route.append(Check("sender.selection", status("position")))
            app.typeText("n")
            route.append(Check("sender.result", sender.value as? String))
        }
        run.labelRoute = route
        XCTAssertEqual(app.state, .runningForeground)
        return run
    }
}
