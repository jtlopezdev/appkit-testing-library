import XCTest

extension VisibleDriver {
    @MainActor
    func exerciseDraft(_ fault: Fault, in window: XCUIElement, app: XCUIApplication) throws -> Run {
        let editors = window.textViews.matching(NSPredicate(format: "label == %@", "Draft"))
        let buttons = window.buttons.matching(NSPredicate(format: "label == %@", "Save draft"))
        XCTAssertEqual(editors.count, 1, window.debugDescription)
        XCTAssertEqual(buttons.count, 1, window.debugDescription)
        let editor = editors.element
        let save = buttons.element
        func status(_ id: String) -> String? {
            let fields = window.staticTexts.matching(NSPredicate(format: "identifier == %@", id))
            XCTAssertEqual(fields.count, 1, window.debugDescription)
            return fields.element.value as? String
        }
        var run = Run(fault: fault)
        func observe(_ step: String) {
            XCTAssertEqual(app.state, .runningForeground)
            run.record(step + ".text", editor.value as? String)
            // XCUIAutomation sees the UI's native selection readout.
            run.record(step + ".selection", status("selection"))
            run.record(step + ".edits", status("edits"))
        }
        run.record("draft.ready", status("saved"))
        run.record("draft.count", String(editors.count))
        run.record("save.count", String(buttons.count))
        run.record("draft.initial", editor.value as? String)
        XCTAssertTrue(editor.isHittable)
        editor.click()
        XCTAssertEqual(app.state, .runningForeground)
        app.typeKey(.downArrow, modifierFlags: [])
        observe("end")
        app.typeKey(.leftArrow, modifierFlags: [])
        observe("left")
        app.typeKey(.leftArrow, modifierFlags: .shift)
        observe("mark")
        app.typeKey(.leftArrow, modifierFlags: .shift)
        observe("pair")
        app.typeKey("b", modifierFlags: .shift)
        observe("replace")
        app.typeKey(.forwardDelete, modifierFlags: [])
        observe("delete")
        app.typeText(" cd")
        observe("append")
        app.typeKey(.leftArrow, modifierFlags: [.option, .shift])
        observe("word")
        app.typeText("tag")
        observe("tag")
        run.draftKeys = status("keys")
        run.record("windows.editor", status("inputWindows"))
        run.record("review.before", status("review"))
        XCTAssertEqual(app.state, .runningForeground)
        app.typeKey(.return, modifierFlags: .command)
        run.record("review.shortcut", status("shortcut"))
        run.record("review.result", status("review"))
        run.record("review.text", editor.value as? String)
        run.record("windows.review", status("inputWindows"))
        if fault == .draftHealthy {
            app.typeKey(.return, modifierFlags: [.shift, .command])
            run.menu = MenuProbe(answer: nil, effect: status("menuRoute"))
        }
        run.record("save.before", status("saved"))
        XCTAssertTrue(save.isHittable)
        save.click()
        run.record("draft.saved", status("saved"))
        run.record("draft.afterSave", editor.value as? String)
        run.mouseDowns = status("pointer")
        if fault == .draftHealthy {
            run.record("windows.declined", status("inputWindows"))
            let samples: [(String, XCUIKeyboardKey, XCUIElement.KeyModifierFlags)] = [
                ("tab", .tab, []), ("shiftTab", .tab, .shift), ("delete", .delete, []),
                ("escape", .escape, []), ("return", .return, []), ("left", .leftArrow, []),
                ("right", .rightArrow, []), ("up", .upArrow, []), ("down", .downArrow, []),
                ("home", .home, []), ("end", .end, []), ("forwardDelete", .forwardDelete, []),
                ("optionDelete", .delete, .option), ("optionForwardDelete", .forwardDelete, .option),
                ("shiftReturn", .return, .shift), ("optionReturn", .return, .option),
                ("shiftHome", .home, .shift), ("shiftEnd", .end, .shift),
                ("extend", .rightArrow, [.shift, .option]), ("shiftDelete", .delete, .shift),
            ]
            let sample = window.textViews.matching(NSPredicate(format: "label == %@", "Key sample")).element
            XCTAssertTrue(sample.isHittable, window.debugDescription)
            sample.click()
            for (id, key, flags) in samples {
                XCTAssertEqual(app.state, .runningForeground)
                app.typeKey(key, modifierFlags: flags)
                run.record("keys." + id, status("keySample"))
            }
            // Request each physical key explicitly. Bulk typeText can choose
            // a different key that produces the same symbol on a US keyboard.
            let punctuation = Dictionary(
                uniqueKeysWithValues: zip("~!@#$%^&*()_+{}|:\"<>?", "\u{60}1234567890-=[]\\;',./"))
            for value in 32...126 {
                let character = Character(try XCTUnwrap(Unicode.Scalar(value)))
                let base = punctuation[character].map(String.init) ?? character.lowercased()
                let flags: XCUIElement.KeyModifierFlags = base == String(character) ? [] : .shift
                XCTAssertEqual(app.state, .runningForeground)
                app.typeKey(XCUIKeyboardKey(rawValue: base), modifierFlags: flags)
                run.record("ascii.\(value)", status("keySample"))
            }
            run.record("windows.sample", status("inputWindows"))
        }
        XCTAssertEqual(app.state, .runningForeground)
        return run
    }
}
