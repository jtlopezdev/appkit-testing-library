import XCTest

extension VisibleDriver {
    @MainActor
    func exerciseFittedControls(_ group: FittedGroup) throws -> [VisibleFitted] {
        let app = XCUIApplication()
        app.launchEnvironment = ["REFERENCE_FITTED": group.id]
        app.launch()
        defer { app.terminate() }
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 5))
        let window = app.windows["Fitted"]
        XCTAssertTrue(window.exists || window.waitForExistence(timeout: 3))
        let witness = window.staticTexts["fittedReceipt"]
        let type: XCUIElement.ElementType =
            switch group.kind {
            case .checkbox: .checkBox
            case .radio: .radioButton
            case .push: .button
            case .toggle: .switch
            }

        var clicks = [VisibleFitted]()
        for (step, row) in FittedGroup.steps.enumerated() {
            let id = group.identifier(row)
            let matching = window.descendants(matching: type).matching(
                NSPredicate(format: "identifier == %@", id))
            XCTAssertEqual(matching.count, 1)
            let target = matching.element
            let name = group.kind == .toggle ? target.label : target.title
            let frame = paneFrame(of: target, in: window)
            let before = FittedValue(target.value.map { String(describing: $0) })
            XCTAssertTrue(target.isEnabled && target.isHittable)
            XCTAssertEqual(app.state, .runningForeground)
            target.click()
            let encoded = try XCTUnwrap(witness.value as? String)
            let data = try XCTUnwrap(Data(base64Encoded: encoded))
            let input = try JSONDecoder().decode(ButtonReceipt<FittedResult>.self, from: data)
            // Stop before another input if a previous step lost its click.
            XCTAssertEqual(input.downs, step + 1)
            XCTAssertEqual(input.ups, step + 1)
            XCTAssertTrue(input.singleClick && input.ready)
            XCTAssertEqual(input.button.recipient, row)
            XCTAssertEqual(input.button.actions.reduce(0, +), step + 1)
            let after = FittedValue(target.value.map { String(describing: $0) })
            let control = FittedControl(id: id, name: name, before: before, after: after)
            clicks.append(VisibleFitted(control: control, frame: frame, receipt: input))
        }
        return clicks
    }
}
