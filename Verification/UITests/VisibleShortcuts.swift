import XCTest

extension VisibleDriver {
    @MainActor
    func exerciseShortcuts(_ fault: Fault, in window: XCUIElement, app: XCUIApplication) throws -> Run {
        func buttons(_ name: String) -> XCUIElementQuery {
            window.buttons.matching(NSPredicate(format: "label == %@", name))
        }
        func status(_ id: String) -> String? {
            let matches = window.staticTexts.matching(NSPredicate(format: "identifier == %@", id))
            XCTAssertEqual(matches.count, 1, window.debugDescription)
            return matches.element.value as? String
        }
        let fields = window.textFields.matching(NSPredicate(format: "label == %@", "Draft title"))
        XCTAssertEqual(fields.count, 1, window.debugDescription)
        let title = fields.element
        let save = buttons("Save")
        var run = Run(fault: fault)
        run.record("shortcuts.title", title.value as? String)
        run.record("review.count", String(buttons("Review").count))
        run.record("save.count", String(save.count))
        run.record("copy.count", String(buttons("Save a copy").count))
        run.record("dismiss.count", String(buttons("Dismiss").count))
        XCTAssertTrue(title.isHittable)
        title.click()
        XCTAssertEqual(app.state, .runningForeground)
        app.typeText("memo")
        run.record("typed.title", title.value as? String)

        var route = [
            Check("typed.commit", status("titleCommit")),
            Check("typed.action", status("titleAtAction")),
        ]
        run.record("review.before", status("review"))
        app.typeKey(.return, modifierFlags: [])
        run.record("review.event", status("reviewEvent"))
        run.record("review.effect", status("review"))
        run.record("review.title", title.value as? String)
        XCTAssertEqual(app.state, .runningForeground)
        route.append(Check("review.commit", status("titleCommit")))
        route.append(Check("review.input", status("titleAtAction")))
        run.record("save.before", status("save"))
        app.typeKey("s", modifierFlags: .command)
        run.record("save.event", status("saveEvent"))
        run.record("save.effect", status("save"))
        run.record("save.title", title.value as? String)
        XCTAssertEqual(app.state, .runningForeground)
        run.record("copy.before", status("copy"))
        app.typeKey("s", modifierFlags: [.command, .shift])
        run.record("copy.event", status("copyEvent"))
        run.record("copy.effect", status("copy"))
        run.record("copy.original", status("save"))
        XCTAssertEqual(app.state, .runningForeground)
        run.record("escape.before", status("dismiss"))
        app.typeKey(.escape, modifierFlags: [])
        run.record("escape.event", status("dismissEvent"))
        run.record("escape.effect", status("dismiss"))
        run.record("escape.title", title.value as? String)
        route.append(Check("escape.input", status("titleAtAction")))
        run.record("flag.before", status("flag"))
        XCTAssertEqual(buttons("Flag").count, 1, window.debugDescription)
        XCTAssertEqual(app.state, .runningForeground)
        app.typeKey("1", modifierFlags: [.command, .shift])
        run.record("flag.event", status("flagEvent"))
        run.record("flag.effect", status("flag"))
        run.record("windows.shortcuts", status("inputWindows"))

        run.record("click.before", status("save"))
        XCTAssertEqual(save.count, 1, window.debugDescription)
        XCTAssertTrue(save.element.isHittable)
        save.element.click()
        run.record("click.effect", status("save"))
        run.record("click.title", title.value as? String)
        route.append(Check("click.commit", status("titleCommit")))
        run.shortcutRoute = route
        run.mouseDowns = status("pointer")
        if fault == .shortcutsHealthy {
            XCTAssertEqual(buttons("Link").count, 1)
            XCTAssertEqual(app.state, .runningForeground)
            app.typeKey("k", modifierFlags: .command)
            run.linkRoute = status("linkRoute")
        }
        XCTAssertEqual(app.state, .runningForeground)
        return run
    }
}
