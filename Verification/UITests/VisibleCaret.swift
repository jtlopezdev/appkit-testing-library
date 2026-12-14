import XCTest

struct CaretUnavailable: Error, CustomStringConvertible {
    let description: String
}

extension VisibleDriver {
    @MainActor
    func exercisePlacement(_ layout: CaretLayout) throws -> VisiblePlacement {
        let app = XCUIApplication()
        app.launchEnvironment = ["REFERENCE_CARET": layout.id]
        app.launch()
        defer { app.terminate() }
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 5))
        let window = app.windows.matching(NSPredicate(format: "title == %@", "Insertion")).element
        XCTAssertTrue(window.waitForExistence(timeout: 5))
        let control = layout.control == .field ? window.textFields["note"] : window.textViews["note"]
        XCTAssertTrue(control.waitForExistence(timeout: 3))
        let status = window.staticTexts["live"]
        func read() throws -> ClickReading {
            let encoded = try XCTUnwrap(status.value as? String)
            let data = try XCTUnwrap(Data(base64Encoded: encoded))
            let sample = try JSONDecoder().decode(ClickReading.self, from: data)
            XCTAssertEqual(sample.id, layout.id)
            XCTAssertTrue(sample.keyWindow)
            return sample
        }

        // Pause only before an input. Keep the first reading and reject a
        // change to any observed editor state or event count during the wait.
        func observe(before input: String? = nil) throws -> (ClickReading, String, ClickReading?) {
            var sample = try read()
            var blocked: ClickReading?
            if let input, sample.extraWindows > 0 {
                let ready = app.windows.matching(NSPredicate(format: "identifier == %@", "Insertion ready"))
                let context = "\(layout.id) before \(input)"
                print("Waiting for input in \(context). \(window.identifier)")
                guard ready.element.waitForExistence(timeout: 3) else {
                    throw CaretUnavailable(
                        description: "Still blocked in \(context). No input sent while blocked.")
                }
                let current = try read()
                guard current.canResume(from: sample) else {
                    throw CaretUnavailable(
                        description: "The state changed in \(context). No further input sent.")
                }
                blocked = sample
                sample = current
            }
            XCTAssertEqual(sample.extraWindows, 0, layout.id)
            return (sample, try XCTUnwrap(control.value as? String), blocked)
        }
        let (before, initialValue, waitingForClick) = try observe(before: "click")
        XCTAssertTrue(before.start)
        XCTAssertEqual(before.downs, 0)
        XCTAssertEqual(before.keys, 0)
        XCTAssertTrue(control.isHittable)
        control.click()
        let (clicked, clickedValue, waitingForKey) = try observe(before: "key")
        XCTAssertEqual(clicked.downs, 1)
        XCTAssertEqual(clicked.clicks, 1)
        XCTAssertEqual(clicked.keys, 0)
        XCTAssertEqual(clicked.marked, false)
        XCTAssertEqual(clicked.selection?.length, 0)
        XCTAssertTrue(clickedValue.utf16.elementsEqual(initialValue.utf16))
        app.typeKey("x", modifierFlags: [])
        let (edited, editedValue, _) = try observe()
        return VisiblePlacement(
            before: before, clicked: clicked, edited: edited, initialValue: initialValue,
            clickedValue: clickedValue, editedValue: editedValue,
            waitingForClick: waitingForClick, waitingForKey: waitingForKey)
    }
}
