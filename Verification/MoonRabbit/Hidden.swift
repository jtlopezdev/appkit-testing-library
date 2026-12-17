// SPDX-FileCopyrightText: 2026 AppKitTesting contributors
// SPDX-License-Identifier: MPL-2.0

import AppKit
import AppKitTesting
import XCTest

@testable import MoonRabbit

final class StudyHidden: XCTestCase {
    @MainActor func testStudy() throws {
        defer { Study.fault = "control" }
        for fault in ["control", "name", "duplicate", "selection", "picker", "badge", "shortcut", "focus"] {
            Study.fault = fault
            let values = try [find(), picker(), badge()]
            print("ATL hidden \(fault) \(values.joined())")
        }
    }

    @MainActor private func find() throws -> String {
        let recorder = AnnouncementRecorder()
        let bar = TerminalFindControls(windowIsKey: { _ in true }, announce: recorder.record)
        let host = try AppKitHost(bar, size: NSSize(width: 320, height: 52))
        defer { host.close() }
        bar.searchText = "zzzz"
        bar.focusSearchField()
        let field = try host.byRole(.textField, subrole: .searchField).exactlyOne()
        let named = field.atLookup.name == "Find in Terminal"
        XCTAssertEqual(try field.textSelection.text, "zzzz")
        var selected = true
        for _ in 0..<2 {
            bar.setFindStatus(.notFound)
            XCTAssertEqual(try host.staticText("No matches").atLookup.value, "No matches")
            XCTAssertTrue(try field.isFocused)
            if try field.textSelection.text != "zzzz" { selected = false }
        }
        let requests = try recorder.messages(in: host)
        XCTAssertTrue(requests == ["No matches"] || requests == ["No matches", "No matches"])
        let once = requests.count == 1
        try host.typePrintableASCII("q")
        let result = try host.byRole(.textField, subrole: .searchField).read()
        XCTAssertEqual(result.value, bar.searchText)
        return [named, once, selected && bar.searchText == "q"].map { $0 ? "1" : "0" }.joined()
    }

    @MainActor private func picker() throws -> String {
        let folder = String(repeating: "worktree/", count: 28)
        let choice = TerminalPaneChoice(
            id: UUID(), title: String(repeating: "Long title ", count: 20),
            folder: folder, position: "Right pane", status: .resultReady, canReveal: false)
        let host = try AppKitHost(TerminalPanePickerCell(choice), size: NSSize(width: 520, height: 46))
        defer { host.close() }
        var fits = true
        for width in [280, 296, 336] {
            try host.resize(to: NSSize(width: width, height: 46))
            for name in ["Right pane", "Result Ready", "Dialog open"] {
                let layout = try host.staticText(name).textLayout
                XCTAssertGreaterThan(layout.intrinsicWidth, 0)
                if !layout.isFullyVisible || layout.frame.width < layout.intrinsicWidth - 1 { fits = false }
            }
            let pathElement = try host.staticText(folder)
            let status = try host.staticText("Result Ready")
            XCTAssertFalse(try status.overlaps(pathElement))
            let path = try pathElement.textLayout
            XCTAssertGreaterThan(path.frame.width, 0)
            XCTAssertLessThan(path.frame.width, path.intrinsicWidth)
        }
        return fits ? "1" : "0"
    }

    @MainActor private func badge() throws -> String {
        let badge = TerminalTabBadge(.resultReady, theme: .moonRabbit)
        let host = try AppKitHost(badge, size: NSSize(width: 14, height: 14))
        defer { host.close() }
        let image = host.byRole(.image)
        XCTAssertEqual(try image.read().name, "Result Ready")
        badge.update(.needsInput(source: nil), theme: .moonRabbit)
        return try image.read().name == "Needs Input" ? "1" : "0"
    }
}
