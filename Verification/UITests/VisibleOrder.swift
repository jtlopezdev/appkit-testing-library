import XCTest

extension VisibleDriver {
    @MainActor
    func exerciseOrder(_ fault: Fault, in window: XCUIElement, app: XCUIApplication) throws -> Run {
        func textField(_ label: String) -> XCUIElementQuery {
            window.textFields.matching(NSPredicate(format: "label == %@", label))
        }
        func status(_ identifier: String) -> String? {
            let matches = window.staticTexts.matching(NSPredicate(format: "identifier == %@", identifier))
            XCTAssertEqual(matches.count, 1, window.debugDescription)
            return matches.element.value as? String
        }
        let quantities = textField("Quantity")
        let references = textField("Reference")
        let notes = textField("Note")
        let buttons = window.buttons.matching(NSPredicate(format: "label == %@", "Confirm"))
        for query in [quantities, references, notes, buttons] {
            XCTAssertEqual(query.count, 1, window.debugDescription)
        }
        let quantity = quantities.element
        let reference = references.element
        let note = notes.element
        let confirm = buttons.element
        var run = Run(fault: fault)
        run.record("order.ready", status("result"))
        run.record("quantity.count", String(quantities.count))
        run.record("reference.count", String(references.count))
        run.record("confirm.count", String(buttons.count))
        run.record("initial.quantity", quantity.value as? String)
        run.record("initial.reference", reference.value as? String)
        run.record("initial.note", note.value as? String)
        run.record("initial.validation", status("validation"))
        run.record("initial.commit", status("commit"))
        run.record("initial.review", status("review"))

        XCTAssertTrue(quantity.isHittable)
        quantity.click()
        XCTAssertEqual(app.state, .runningForeground)
        app.typeText("0")
        run.record("zero.quantity", quantity.value as? String)
        run.record("zero.edits", status("edits"))
        run.record("zero.commit", status("commit"))
        app.typeKey(.tab, modifierFlags: [])
        run.record("rejected.quantity", quantity.value as? String)
        run.record("rejected.validation", status("validation"))
        run.record("rejected.commit", status("commit"))

        XCTAssertEqual(app.state, .runningForeground)
        app.typeKey(.delete, modifierFlags: [])
        run.record("cleared.quantity", quantity.value as? String)
        run.record("cleared.reference", reference.value as? String)
        run.record("cleared.edits", status("edits"))
        app.typeText("12")
        run.record("corrected.quantity", quantity.value as? String)
        run.record("corrected.reference", reference.value as? String)
        run.record("corrected.edits", status("edits"))
        run.record("corrected.commit", status("commit"))
        app.typeKey(.tab, modifierFlags: [])
        run.record("tab.validation", status("validation"))
        run.record("tab.commit", status("commit"))
        run.record("tab.reference", reference.value as? String)

        XCTAssertEqual(app.state, .runningForeground)
        app.typeText("ok")
        run.record("typed.quantity", quantity.value as? String)
        run.record("typed.reference", reference.value as? String)
        run.record("typed.note", note.value as? String)
        run.record("typed.edits", status("edits"))
        run.record("typed.review", status("review"))
        app.typeKey(.return, modifierFlags: [])
        run.record("return.review", status("review"))
        run.record("return.reference", reference.value as? String)
        run.record("return.result", status("result"))
        XCTAssertTrue(confirm.isHittable)
        confirm.click()
        run.record("confirm.result", status("result"))
        run.record("confirm.commit", status("commit"))
        run.record("confirm.review", status("review"))
        run.mouseDowns = status("pointer")

        let suffixes = textField("Suffix")
        XCTAssertEqual(suffixes.count, 1)
        let suffix = suffixes.element
        run.record("append.before", suffix.value as? String)
        XCTAssertTrue(suffix.isHittable)
        suffix.click()
        XCTAssertEqual(app.state, .runningForeground)
        app.typeKey(.rightArrow, modifierFlags: [])
        app.typeText("x")
        run.record("append.after", suffix.value as? String)
        if fault == .orderHealthy {
            let original = note.value as? String
            XCTAssertTrue(note.isHittable)
            note.click()
            XCTAssertEqual(app.state, .runningForeground)
            app.typeText("x")
            run.prefilledField = [
                Check("before", original), Check("after", note.value as? String),
                Check("mouseDowns", status("notePointer")),
            ]
        }
        XCTAssertEqual(app.state, .runningForeground)
        return run
    }
}
