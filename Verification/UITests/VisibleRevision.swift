import XCTest

private struct HeadingUnavailable: Error, CustomStringConvertible {
    let before: String
    let state: String?
    var description: String {
        "The heading editor was unavailable before \(before). Last state was \(state ?? "unknown"). No key sent."
    }
}

extension VisibleDriver {
    @MainActor
    func exerciseRevision(_ fault: Fault, in window: XCUIElement, app: XCUIApplication) throws -> Run {
        func labeled(_ text: String) -> NSPredicate { NSPredicate(format: "label == %@", text) }
        func status(_ id: String) -> String? {
            let query = window.staticTexts.matching(NSPredicate(format: "identifier == %@", id))
            XCTAssertEqual(query.count, 1, window.debugDescription)
            return query.element.value as? String
        }
        let heading = window.textFields.matching(labeled("Heading"))
        let search = window.searchFields.matching(labeled("Find"))
        let body = window.textViews.matching(labeled("Note"))
        let publish = window.buttons.matching(labeled("Publish"))
        var run = Run(fault: fault)
        run.record("heading.count", String(heading.count))
        run.record("find.count", String(search.count))
        run.record("doc.count", String(body.count))
        run.record("publish.count", String(publish.count))
        run.record("heading.initial", heading.element.value as? String)
        run.record("find.initial", search.element.value as? String)
        run.record("doc.initial", body.element.value as? String)
        func key(_ id: String, _ key: XCUIKeyboardKey, _ flags: XCUIElement.KeyModifierFlags) {
            XCTAssertEqual(app.state, .runningForeground)
            app.typeKey(key, modifierFlags: flags)
            run.record(id, status("position"))
        }
        func headingArrow(_ id: String, _ arrow: XCUIKeyboardKey, _ flags: XCUIElement.KeyModifierFlags)
            throws
        {
            // Wait for the input route before a vertical key. A key-equivalent
            // offer cannot establish that the field editor received that key.
            if arrow == .upArrow || arrow == .downArrow {
                let query = NSPredicate(format: "identifier == %@ AND value == %@", "headingReady", "Ready")
                let ready = window.staticTexts.matching(query).element
                if !ready.exists {
                    print("Waiting for the heading editor before \(id).")
                    guard ready.waitForExistence(timeout: 3) else {
                        throw HeadingUnavailable(before: id, state: status("headingReady"))
                    }
                }
            }
            key(id, arrow, flags)
        }
        XCTAssertTrue(heading.element.isHittable)
        heading.element.click()
        try headingArrow("heading.left", .leftArrow, .command)
        try headingArrow("heading.first", .rightArrow, .shift)
        try headingArrow("heading.collapse", .upArrow, [.command, .shift])
        try headingArrow("heading.end", .rightArrow, .command)
        try headingArrow("heading.full", .leftArrow, [.command, .shift])
        try headingArrow("heading.down", .downArrow, .command)
        try headingArrow("heading.step", .leftArrow, [])
        try headingArrow("heading.tail", .downArrow, [.command, .shift])
        try headingArrow("heading.back", .upArrow, [.command, .shift])
        let commands = status("headingCommands")
        app.typeText("Log")
        run.record("heading.after", heading.element.value as? String)
        key("find.tab", .tab, [])
        key("find.down", .downArrow, .command)
        app.typeText("e")
        run.record("find.query", search.element.value as? String)
        run.record("find.preview", status("matches"))
        run.record("heading.unchanged", heading.element.value as? String)
        XCTAssertTrue(body.element.isHittable)
        body.element.click()
        key("doc.end", .downArrow, .command)
        key("doc.line", .leftArrow, .command)
        key("doc.last", .rightArrow, [.command, .shift])
        key("doc.start", .upArrow, .command)
        key("doc.all", .downArrow, [.command, .shift])
        key("doc.right", .rightArrow, .command)
        key("doc.word", .leftArrow, [.command, .shift])
        key("doc.reverse", .upArrow, [.command, .shift])
        app.typeText("Hi")
        run.record("doc.text", body.element.value as? String)
        run.record("doc.caret", status("position"))
        run.record("doc.trace", status("trace"))
        run.record("doc.edits", status("edits"))
        run.record("heading.final", heading.element.value as? String)
        run.record("find.after", status("matches"))
        run.record("publish.before", status("published"))
        XCTAssertTrue(publish.element.isHittable)
        publish.element.click()
        run.record("revision.receipt", status("published"))
        run.record("publish.after", body.element.value as? String)
        run.record("popups.before", status("popups"))
        run.mouseDowns = status("pointer")
        var route = [
            Check("other.offers", status("otherOffers")),
            Check("focused.offers", status("focusedOffers")),
            Check("heading.commands", commands),
        ]
        if fault == .revisionHealthy {
            XCTAssertTrue(heading.element.isHittable)
            heading.element.click()
            app.typeKey(.rightArrow, modifierFlags: [])
            route.append(Check("heading.start", status("position")))
            app.typeKey(.leftArrow, modifierFlags: .command)
            route.append(Check("heading.moved", status("position")))
            route.append(Check("heading.intercepts", status("intercepts")))
            app.typeText("!")
            route.append(Check("heading.edit", heading.element.value as? String))
            // Only the visible app enters menu tracking. Wait for dismissal
            // before navigating to the combo box. Never repeat either key.
            app.typeKey(.tab, modifierFlags: [])
            app.typeKey(.downArrow, modifierFlags: .command)
            let marker = app.menuItems["Previous term"]
            route.append(Check("search.item", String(marker.exists || marker.waitForExistence(timeout: 2))))
            route.append(Check("search.tracking", status("popups")))
            app.typeKey(.escape, modifierFlags: [])
            XCTAssertTrue(marker.waitForNonExistence(timeout: 2))
            app.typeKey(.tab, modifierFlags: [])
            app.typeKey(.downArrow, modifierFlags: [])
            route.append(Check("combo.tracking", status("popups")))
            app.typeKey(.escape, modifierFlags: [])
        }
        run.revisionRoute = route
        XCTAssertEqual(app.state, .runningForeground)
        return run
    }
}
