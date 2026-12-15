import XCTest

extension VisibleDriver {
    @MainActor
    func exerciseCheckboxes(_ group: CheckboxGroup) throws -> [VisibleCheckbox] {
        let app = XCUIApplication()
        app.launchEnvironment = ["REFERENCE_CHECKBOXES": group.id]
        app.launch()
        defer { app.terminate() }
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 5))
        let window = app.windows["Checkboxes"]
        XCTAssertTrue(window.exists || window.waitForExistence(timeout: 3))
        XCTAssertEqual(window.checkBoxes.count, group.widths.count)
        let witness = window.staticTexts["checkboxReceipt"]
        var clicks = [VisibleCheckbox]()
        for row in group.widths.indices {
            let id = group.identifier(row)
            let box = window.checkBoxes.matching(NSPredicate(format: "identifier == %@", id))
            XCTAssertEqual(box.count, 1)
            let target = box.element
            let title = target.title
            let size = target.frame.size
            let before = target.value.map { String(describing: $0) }
            XCTAssertTrue(target.isEnabled && target.isHittable)
            XCTAssertEqual(app.state, .runningForeground)
            target.click()
            let after = target.value.map { String(describing: $0) }
            let source = try XCTUnwrap(witness.value as? String)
            let data = try XCTUnwrap(Data(base64Encoded: source))
            let receipt = try JSONDecoder().decode(CheckboxReceipt.self, from: data)
            clicks.append(
                VisibleCheckbox(
                    id: id, title: title, size: size, before: before, after: after, receipt: receipt))
        }
        return clicks
    }
}
