// SPDX-FileCopyrightText: 2026 AppKitTesting contributors
// SPDX-License-Identifier: MPL-2.0

import XCTest

final class MigrationTests: XCTestCase {
    @MainActor
    func testMigration() throws {
        continueAfterFailure = false
        addUIInterruptionMonitor(withDescription: "Uninterrupted migration checks") { _ in
            XCTFail("An interruption blocked a migration check.")
            return false
        }
        var observations: [[String]] = []
        for name in [
            "complete", "replace", "resize", "collapse", "healthy", "otherRow", "otherWindow",
            "extraDestination", "wrongPriority", "touch", "overlap", "minimum", "lower",
        ] {
            observations.append([name, try exercise(name)])
        }
        let attachment = XCTAttachment(
            data: try JSONEncoder().encode(observations), uniformTypeIdentifier: "public.json")
        attachment.name = "migration-observations"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    @MainActor
    private func exercise(_ name: String) throws -> String {
        let app = XCUIApplication()
        app.launchEnvironment = ["MIGRATION_CASE": name]
        app.launch()
        defer { app.terminate() }
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 5))
        func titled(_ title: String) -> XCUIElement {
            let result = app.windows.matching(NSPredicate(format: "title == %@", title)).element
            XCTAssertTrue(result.waitForExistence(timeout: 4))
            return result
        }
        func labeled(_ text: String) -> NSPredicate { NSPredicate(format: "label == %@", text) }
        func key(_ key: String, _ flags: XCUIElement.KeyModifierFlags = []) {
            XCTAssertEqual(app.state, .runningForeground)
            app.typeKey(key, modifierFlags: flags)
        }
        switch name {
        case "complete", "replace", "resize", "collapse":
            let search = titled("Search").searchFields.matching(labeled("Filter")).element
            XCTAssertTrue(search.isHittable)
            search.click()
            XCTAssertEqual(app.state, .runningForeground)
            app.typeText("blue")
            XCTAssertEqual(search.value as? String, "blue")
            key("a", .command)
            key("j", .command)
            let updated = titled("Complete")
            if name == "resize" || name == "collapse" { XCTAssertEqual(updated.frame.width, 320) }
            let field = updated.searchFields.matching(labeled("Filter")).element
            XCTAssertEqual(field.value as? String, "blue")
            // Send the next keystroke without refocusing the matching field.
            key("x")
            return try XCTUnwrap(field.value as? String)
        case "touch", "overlap":
            let window = titled("Labels")
            let first = window.staticTexts.matching(NSPredicate(format: "value == %@", "Ready")).element
            let second = window.staticTexts.matching(NSPredicate(format: "value == %@", "Today")).element
            let a = first.frame
            let b = second.frame
            XCTAssertFalse(a.isEmpty || b.isEmpty)
            XCTAssertEqual(a.minY, b.minY)
            XCTAssertLessThan(a.minX, b.minX)
            // Accessibility frames can be inset. A smaller gap alone does
            // not violate the assertion that these rectangles do not overlap.
            let intersection = a.intersection(b)
            print("MIGRATION  \(name) accessibility gap=\(b.minX - a.maxX)")
            return String(describing: intersection.isEmpty ? 0 : intersection.width)
        case "minimum", "lower":
            XCTAssertEqual(titled("Minimum").frame.width, 124)
            key("j", .command)
            return String(describing: titled("Complete").frame.width)
        default:
            let owner = titled("Records")
            let neighbor = titled("Neighbor")
            // The stock buttons have titles and no explicit accessibility labels.
            let saveTitle = NSPredicate(format: "title == %@", "Save")
            XCTAssertEqual(owner.buttons.matching(saveTitle).count, 2)
            XCTAssertEqual(neighbor.buttons.matching(saveTitle).count, 2)
            let row = owner.groups.matching(labeled("Ada")).element
            let save = row.buttons.matching(saveTitle).element
            XCTAssertTrue(save.isHittable)
            save.click()
            let result = app.windows.matching(NSPredicate(format: "title BEGINSWITH %@", "Records|")).element
            XCTAssertTrue(result.waitForExistence(timeout: 4))
            let feedback = result.groups.matching(labeled("Ada")).element.staticTexts.element
            XCTAssertEqual(feedback.value as? String, "Saved")
            return result.title
        }
    }
}
