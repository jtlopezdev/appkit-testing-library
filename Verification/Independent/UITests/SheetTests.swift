import XCTest

private struct UnavailableSheet: Error, CustomStringConvertible {
    let before: String
    let state: String
    var description: String {
        "The sheet is unavailable before \(before). State was \(state). Stopped before that action."
    }
}

final class SheetTests: XCTestCase {
    @MainActor
    func testSheets() throws {
        continueAfterFailure = false
        addUIInterruptionMonitor(withDescription: "Uninterrupted form edits") { _ in
            XCTFail("An interruption blocked the study.")
            return false
        }
        var results: [Trace] = []
        for scenario in ["url", "file", "torrent"] {
            for method in ["click", "return"] {
                results.append(try exercise(scenario, method: method))
            }
        }
        let evidence = XCTAttachment(
            data: try JSONEncoder().encode(results), uniformTypeIdentifier: "public.json")
        evidence.name = "controller-observations"
        evidence.lifetime = .keepAlways
        add(evidence)
    }

    @MainActor
    private func exercise(_ scenario: String, method: String) throws -> Trace {
        let app = XCUIApplication()
        app.launchEnvironment = ["STUDY_FORM": scenario]
        app.launch()
        defer { app.terminate() }
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 5))
        let owner = app.windows.matching(NSPredicate(format: "title BEGINSWITH %@", "Study|")).element
        XCTAssertTrue(owner.waitForExistence(timeout: 4))
        let sheets = app.sheets
        XCTAssertTrue(sheets.firstMatch.waitForExistence(timeout: 4))
        let field = app.textFields.element
        XCTAssertEqual(app.textFields.count, 1)
        let title = scenario == "url" ? "Open" : "Rename"
        let submit = app.buttons.matching(NSPredicate(format: "title == %@", title)).element
        let cancel = app.buttons.matching(NSPredicate(format: "title == %@", "Cancel")).element
        var result = Trace(scenario: scenario, method: method)
        func requireSheet(before action: String) throws {
            let ready = app.windows.matching(NSPredicate(format: "identifier == %@", "Study sheet ready"))
                .element
            if !ready.exists {
                print("Waiting before \(action). State was \(owner.identifier).")
                guard ready.waitForExistence(timeout: 3) else {
                    throw UnavailableSheet(before: action, state: owner.identifier)
                }
            }
        }

        func read(_ point: String) throws {
            XCTAssertEqual(app.state, .runningForeground)
            XCTAssertTrue(field.isEnabled)
            let value = try XCTUnwrap(field.value as? String)
            XCTAssertTrue(owner.title.hasSuffix("|None"))
            result.samples.append(Sample(point, value, submit.isEnabled, cancel.isEnabled))
        }

        try read("start")
        try requireSheet(before: "field click")
        XCTAssertTrue(field.isHittable)
        field.click()
        if scenario == "url" {
            for (key, step) in [
                ("https", "scheme"), (":", "colon"), ("/", "slash"), ("/", "prefix"), ("x", "suffix"),
            ] {
                app.typeText(key)
                try read(step)
            }
            app.typeKey(.delete, modifierFlags: [])
            try read("back")
            app.typeText("example.invalid")
        } else {
            app.typeKey(.rightArrow, modifierFlags: .command)
            app.typeText("x")
            try read("changed")
            app.typeKey(.delete, modifierFlags: [])
            try read("restored")
            app.typeKey(.leftArrow, modifierFlags: [.shift, .command])
            app.typeKey(.delete, modifierFlags: [])
            try read("empty")
            app.typeText("report")
        }
        try read("complete")
        if method == "click" {
            try requireSheet(before: "button click")
            XCTAssertTrue(submit.isHittable)
            submit.click()
        } else {
            try requireSheet(before: "Return")
            app.typeKey(.return, modifierFlags: [])
        }
        if scenario == "url" { XCTAssertTrue(sheets.firstMatch.waitForNonExistence(timeout: 4)) }
        let facts = owner.title.components(separatedBy: "|")
        XCTAssertEqual(facts.count, 4)
        result.downs = try XCTUnwrap(Int(facts[1]))
        result.returns = try XCTUnwrap(Int(facts[2]))
        result.request = facts[3]
        return result
    }
}
