// SPDX-FileCopyrightText: 2026 AppKitTesting contributors
// SPDX-License-Identifier: MPL-2.0

import AppKit
import XCTest

/// External observations only. The test bundle contains no application or model code.
final class NotebookJourney: XCTestCase {
    @MainActor func testKeyboardOnly() throws { try check("keyboard") }
    @MainActor func testMenuAndTagEditor() throws { try check("menu") }
    @MainActor func testWrongInitialFocus() throws { try check("wrongFocus") }
    @MainActor func testStaleWrite() throws { try check("staleWrite") }
    @MainActor func testStalePaint() throws { try check("stalePaint") }

    @MainActor
    private func check(_ scenario: String) throws {
        func stage(_ event: String) {
            print("INTEGRATION STAGE \(scenario) \(event)")
        }
        stage("entered")
        continueAfterFailure = false
        addUIInterruptionMonitor(withDescription: "Require an uninterrupted journey") { _ in
            XCTFail("Unexpected interruption")
            return false
        }
        let token = try XCTUnwrap(ProcessInfo.processInfo.environment["NOTEBOOK_" + scenario])
        XCTAssertEqual(UUID(uuidString: token)?.uuidString, token)
        let folder = URL(fileURLWithPath: "/private/tmp/Notebook-" + token, isDirectory: true)
        let file = folder.appendingPathComponent("card.json")
        stage("seed")
        let original = Data(#"{"title":"atlas","owner":"kim","revision":0}"#.utf8)
        XCTAssertEqual(try Data(contentsOf: file), original)
        stage("application")
        let app = XCUIApplication()
        defer { app.terminate() }
        let window = app.windows["Notebook"]
        let sheet = app.sheets.firstMatch
        let title = app.textFields.matching(NSPredicate(format: "label == %@", "Title"))
        let owner = app.textFields.matching(NSPredicate(format: "label == %@", "Owner"))
        let savedOwner = scenario == "staleWrite" ? "kim" : "lee"

        func measured(_ detail: String) {
            print("INTEGRATION CHECK \(scenario) \(detail)")
        }
        func launch(_ fault: String) {
            app.launchEnvironment = ["NOTEBOOK_TOKEN": token, "NOTEBOOK_CASE": fault]
            stage("launch")
            app.launch()
            stage("launched")
            XCTAssertTrue(app.wait(for: .runningForeground, timeout: 5))
            XCTAssertTrue(window.waitForExistence(timeout: 5))
            XCTAssertFalse(sheet.exists)
            stage("window")
        }
        func text(_ id: String) -> XCUIElement {
            let labels = window.staticTexts.matching(NSPredicate(format: "identifier == %@", id))
            XCTAssertEqual(labels.count, 1)
            return labels.element
        }
        func persisted(_ name: String, _ person: String, _ revision: Int) throws {
            let bytes = try Data(contentsOf: file)
            let json = try XCTUnwrap(try JSONSerialization.jsonObject(with: bytes) as? [String: Any])
            XCTAssertEqual(Set(json.keys), ["title", "owner", "revision"])
            XCTAssertEqual(json["title"] as? String, name)
            XCTAssertEqual(json["owner"] as? String, person)
            XCTAssertEqual(json["revision"] as? Int, revision)
        }
        func dashboard(_ name: String, _ person: String, _ status: String, _ color: String) throws {
            XCTAssertEqual(app.state, .runningForeground)
            XCTAssertEqual(text("cardTitle").value as? String, name)
            XCTAssertEqual(text("cardOwner").value as? String, person)
            let marker = text("saveState")
            XCTAssertEqual(marker.value as? String, status)
            stage("indicator")
            let indicator = window.images.matching(NSPredicate(format: "identifier == %@", "indicator"))
            XCTAssertEqual(indicator.count, 1)
            XCTAssertEqual(indicator.element.label, "Save indicator")
            stage("screenshot")
            XCTAssertEqual(try fill(of: indicator.element), color)
        }
        func fields(_ name: String, _ person: String) {
            XCTAssertEqual(title.count, 1)
            XCTAssertEqual(owner.count, 1)
            XCTAssertEqual(title.element.value as? String, name)
            XCTAssertEqual(owner.element.value as? String, person)
        }
        func edit(menu: Bool = false) {
            if menu {
                let card = app.menuBars.menuBarItems["Card"]
                XCTAssertTrue(card.isHittable)
                card.click()
                let item = app.menuItems["Edit details"]
                XCTAssertTrue(item.waitForExistence(timeout: 3))
                XCTAssertTrue(item.isEnabled)
                item.click()
            } else {
                app.typeKey("e", modifierFlags: .command)
            }
            XCTAssertTrue(sheet.waitForExistence(timeout: 5))
            XCTAssertEqual(app.sheets.count, 1)
            // Native push buttons expose their title separately from an explicit AX label.
            for name in ["Save", "Cancel"] {
                let buttons = sheet.buttons.matching(NSPredicate(format: "title == %@", name))
                let labels = sheet.buttons.matching(NSPredicate(format: "label == %@", name))
                stage("\(name) titles=\(buttons.count) labels=\(labels.count)")
                XCTAssertEqual(buttons.count, 1)
                XCTAssertTrue(buttons.element.isHittable)
                XCTAssertTrue(buttons.element.isEnabled)
            }
        }
        func replace(_ value: String) {
            app.typeKey("a", modifierFlags: .command)
            app.typeText(value)
        }
        func cancel() {
            app.typeKey(.escape, modifierFlags: [])
            XCTAssertTrue(sheet.waitForNonExistence(timeout: 5))
        }

        launch(scenario)
        try dashboard("atlas", "kim", "Draft", "red")
        measured("launch title=atlas owner=kim state=Draft fill=red")
        if scenario == "menu" {
            try tags(in: window, app: app)
            measured("tags invalid=Enter-a-tag return=Added-swift cleared=yes")
        }
        edit(menu: scenario == "menu")
        fields("atlas", "kim")
        measured(
            "sheet via=\(scenario == "menu" ? "Card-menu" : "Command-E") fields=Title,Owner buttons=Save,Cancel"
        )
        // Typing proves the actual responder. There is no focus repair or input retry.
        replace("pearl")
        if scenario == "wrongFocus" {
            fields("atlas", "pearl")
            cancel()
            try dashboard("atlas", "kim", "Draft", "red")
            XCTAssertEqual(try Data(contentsOf: file), original)
            measured("misdirected title=atlas owner=pearl")
            measured("escape dashboard=unchanged file=unchanged")
            print("INTEGRATION PASS wrongFocus detected=owner-edited-instead-of-title")
            return
        }
        fields("pearl", "kim")
        measured("focus title=pearl owner=kim")
        app.typeKey("a", modifierFlags: .command)
        app.typeKey(.delete, modifierFlags: [])
        app.typeKey(.return, modifierFlags: [])
        XCTAssertTrue(sheet.exists)
        let error = app.staticTexts.matching(NSPredicate(format: "value == %@", "Enter a title"))
        XCTAssertTrue(error.element.waitForExistence(timeout: 3))
        fields("", "kim")
        XCTAssertEqual(try Data(contentsOf: file), original)
        app.typeText("orbit")
        fields("orbit", "kim")
        measured("validation empty=Enter-a-title file=unchanged recovery=orbit")
        app.typeKey(.tab, modifierFlags: [])
        replace("lee")
        fields("orbit", "lee")
        measured("tab title=orbit owner=lee")
        app.typeKey(.tab, modifierFlags: .shift)
        replace("delta")
        fields("delta", "lee")
        measured("shift-tab title=delta owner=lee")
        app.typeKey(.return, modifierFlags: [])
        XCTAssertTrue(sheet.waitForNonExistence(timeout: 5))
        let color = scenario == "stalePaint" ? "red" : "green"
        try dashboard("delta", "lee", "Saved 1", color)
        try persisted("delta", savedOwner, 1)
        measured("save number=1 displayedOwner=lee storedOwner=\(savedOwner) fill=\(color)")
        let saved = try Data(contentsOf: file)

        edit()
        fields("delta", "lee")
        replace("discard")
        fields("discard", "lee")
        cancel()
        try dashboard("delta", "lee", "Saved 1", color)
        XCTAssertEqual(try Data(contentsOf: file), saved)
        measured("escape dashboard=unchanged file=unchanged")
        app.terminate()
        XCTAssertTrue(app.wait(for: .notRunning, timeout: 5))
        launch("keyboard")
        try dashboard("delta", savedOwner, "Saved 1", "green")
        try persisted("delta", savedOwner, 1)
        measured("relaunch title=delta owner=\(savedOwner) number=1 fill=green")
        print(
            "INTEGRATION PASS \(scenario) title=delta owner=lee fill=\(color) stored=\(savedOwner) reopened=\(savedOwner)"
        )
    }

    @MainActor
    private func tags(in window: XCUIElement, app: XCUIApplication) throws {
        let field = window.textFields.matching(NSPredicate(format: "label == %@", "Tag")).element
        let buttons = window.buttons.matching(NSPredicate(format: "title == %@", "Add tag"))
        let labels = window.buttons.matching(NSPredicate(format: "label == %@", "Add tag"))
        print("INTEGRATION STAGE menu Add-tag titles=\(buttons.count) labels=\(labels.count)")
        XCTAssertEqual(buttons.count, 1)
        let add = buttons.element
        XCTAssertTrue(field.isHittable)
        XCTAssertTrue(add.isHittable)
        field.click()
        add.click()
        let error = window.staticTexts.matching(NSPredicate(format: "value == %@", "Enter a tag"))
        XCTAssertTrue(error.element.waitForExistence(timeout: 3))
        app.typeText("swift")
        XCTAssertEqual(field.value as? String, "swift")
        app.typeKey(.return, modifierFlags: [])
        let added = window.staticTexts.matching(NSPredicate(format: "value == %@", "Added swift"))
        XCTAssertTrue(added.element.waitForExistence(timeout: 3))
        XCTAssertEqual(field.value as? String, "")
    }

    /// Inspect a 5 x 5 patch of the rendered status indicator. Keep only the color classification.
    @MainActor
    private func fill(of marker: XCUIElement) throws -> String {
        let image = try XCTUnwrap(NSBitmapImageRep(data: marker.screenshot().pngRepresentation))
        let x = image.pixelsWide * 4 / 5
        let y = image.pixelsHigh / 2
        guard x > 2, y > 2, x + 2 < image.pixelsWide, y + 2 < image.pixelsHigh else { return "small" }
        var red = 0
        var green = 0
        for i in (x - 2)...(x + 2) {
            for j in (y - 2)...(y + 2) {
                let c = try XCTUnwrap(image.colorAt(x: i, y: j)?.usingColorSpace(.sRGB))
                if c.redComponent - c.greenComponent > 0.35 { red += 1 }
                if c.greenComponent - c.redComponent > 0.35 { green += 1 }
            }
        }
        return red == 25 ? "red" : green == 25 ? "green" : "mixed"
    }
}
