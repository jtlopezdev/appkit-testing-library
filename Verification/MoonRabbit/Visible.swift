// SPDX-FileCopyrightText: 2026 AppKitTesting contributors
// SPDX-License-Identifier: MPL-2.0

import AppKit
import XCTest

extension TerminalAccessibilityAuditTests {
    @MainActor func testStudy() throws {
        for fault in ["control", "name", "duplicate", "selection", "shortcut", "focus"] {
            try studyFind(fault)
        }
        for fault in ["control", "picker"] {
            let app = try launchFixture(.picker, fault: fault)
            defer { app.terminate() }
            let status = app.tables["Terminal panes"].staticTexts["Result Ready"]
            XCTAssertTrue(status.waitForExistence(timeout: 5))
            let width = ("Result Ready" as NSString).size(withAttributes: [
                .font: NSFont.systemFont(ofSize: NSFont.systemFontSize, weight: .medium)
            ]).width
            let picture = XCTAttachment(screenshot: status.screenshot())
            picture.name = "Status-\(fault)"
            picture.lifetime = .keepAlways
            add(picture)
            print("ATL visible picker \(fault) \(status.frame.width >= width ? 1 : 0)")
        }
        for fault in ["control", "badge"] {
            let app = try launchFixture(fault: fault)
            defer { app.terminate() }
            app.typeText("blocked\n")
            expectTerminalOutput("input requested", in: app)
            app.typeKey("t", modifierFlags: .command)
            let tab = app.tabGroups.firstMatch.tabs.element(boundBy: 0)
            XCTAssertTrue(tab.images.firstMatch.waitForExistence(timeout: 5))
            print("ATL visible badge \(fault) \(tab.images["Needs Input"].exists ? 1 : 0)")
        }
    }

    @MainActor private func studyFind(_ fault: String) throws {
        let log = try temporaryFolder().appendingPathComponent("requests")
        let app = try launchFixture(fault: fault, log: log)
        defer { app.terminate() }
        splitWindow(app)
        app.typeKey("f", modifierFlags: .command)
        guard app.searchFields.firstMatch.waitForExistence(timeout: 4) else {
            XCTAssertEqual(app.textViews.count, 2)
            XCTAssertEqual(app.state, .runningForeground)
            print("ATL visible find \(fault) 0----")
            return
        }
        XCTAssertEqual(app.searchFields.count, 1)
        let search = app.searchFields.element
        let named = app.searchFields["Find in Terminal"].exists
        app.typeText("zzzz")
        XCTAssertEqual(search.value as? String, "zzzz")
        XCTAssertTrue(app.staticTexts["No matches"].waitForExistence(timeout: 5))
        app.typeKey("a", modifierFlags: .command)
        app.typeKey(.return, modifierFlags: [])
        XCTAssertTrue(app.staticTexts["No matches"].exists)
        let requests = try String(contentsOf: log, encoding: .utf8)
        XCTAssertTrue(requests == "request\n" || requests == "request\nrequest\n")
        app.typeText("q")
        let replaced = search.value as? String == "q"
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(search.waitForNonExistence(timeout: 5))
        app.typeText("study-focus\n")
        expectTerminalOutput("fixture received study-focus", in: app)
        let right = app.textViews.element(boundBy: 1)
        let restored = (right.value as? String)?.contains("fixture received study-focus") == true
        let left = app.textViews.element(boundBy: 0)
        let misplaced = (left.value as? String)?.contains("fixture received study-focus") == true
        XCTAssertNotEqual(restored, misplaced)
        let bits = [true, named, requests == "request\n", replaced, restored]
        print("ATL visible find \(fault) \(bits.map { $0 ? "1" : "0" }.joined())")
    }
}
