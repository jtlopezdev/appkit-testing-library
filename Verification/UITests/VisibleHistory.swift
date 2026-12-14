import XCTest

extension VisibleDriver {
    @MainActor
    func exerciseHistory(_ fault: Fault, in window: XCUIElement, app: XCUIApplication) throws -> Run {
        func named(_ label: String) -> NSPredicate { NSPredicate(format: "label == %@", label) }
        func status(_ id: String) -> String? {
            let fields = window.staticTexts.matching(NSPredicate(format: "identifier == %@", id))
            XCTAssertEqual(fields.count, 1, window.debugDescription)
            return fields.element.value as? String
        }
        func click(_ name: String) {
            let button = window.buttons.matching(named(name)).element
            XCTAssertTrue(button.isHittable)
            button.click()
        }
        let captions = window.textViews.matching(named("Caption"))
        let field = captions.element
        var run = Run(fault: fault)
        func sample(_ step: String) {
            XCTAssertEqual(app.state, .runningForeground)
            run.record("\(step).text", field.value as? String)
            run.record("\(step).selection", status("position"))
            run.record("\(step).preview", status("preview"))
            run.record("\(step).history", status("history"))
        }
        run.record("caption.count", String(captions.count))
        run.record("caption.initial", field.value as? String)
        run.record("history.before", status("receipt"))
        XCTAssertTrue(field.isHittable)
        field.click()
        app.typeText("cat")
        sample("typed")
        app.typeKey(.leftArrow, modifierFlags: .shift)
        sample("selected")
        app.typeText("r")
        sample("corrected")
        app.typeKey("z", modifierFlags: .command)
        sample("undo")
        var route = [Check("undo", status("route"))]
        app.typeKey("z", modifierFlags: [.command, .shift])
        sample("redo")
        route.append(Check("redo", status("route")))
        click("Undo")
        sample("again")
        app.typeKey(.rightArrow, modifierFlags: .command)
        app.typeText("!")
        sample("branch")
        click("Redo")
        sample("discarded")
        func indicatorColors() throws -> String {
            let fills = try ["Current", "Delayed"].map { name in
                try fill(of: window.images.matching(named(name)).element)
            }
            return fills.joined(separator: " ")
        }
        let before = try fault == .historyHealthy ? indicatorColors() : nil
        click("Save caption")
        run.record("history.receipt", status("receipt"))
        run.mouseDowns = status("pointer")
        route.append(Check("all", status("route")))
        route.append(Check("downs", status("downs")))
        route.append(Check("editor", status("engine")))
        if fault == .historyHealthy {
            route.append(Check("before.repaint", before))
            route.append(try Check("saved.repaint", indicatorColors()))
            route.append(Check("initial", status("version")))
            for label in ["Original", "Backup"] {
                let tile = window.buttons.matching(named(label)).element
                XCTAssertTrue(tile.isHittable)
                tile.doubleClick()
                route.append(Check(label.lowercased(), status("version")))
                route.append(Check(label.lowercased() + ".downs", status("downs")))
            }
        }
        run.historyRoute = route
        XCTAssertEqual(app.state, .runningForeground)
        return run
    }
}
