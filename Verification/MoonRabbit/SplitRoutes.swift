// SPDX-FileCopyrightText: 2026 AppKitTesting contributors
// SPDX-License-Identifier: MPL-2.0

import AppKit
import AppKitTesting
import Testing

@testable import MoonRabbit

@MainActor
@Suite(.serialized)
struct SplitRoutes {
    enum Change: String {
        case control, window, dismissal, transfer, restored
    }

    @Test func destinations() async throws {
        for change in [Change.control, .window, .dismissal, .transfer, .restored] {
            if change != .dismissal && change != .transfer {
                try await offer(change)
            }
            for pinned in [false, true] {
                try await edit(change, pinned: pinned)
            }
        }
        for variant in ["control", "sameTitle", "restored"] { try pick(variant) }
    }

    // The two rendered rows are indistinguishable. After a reorder, check
    // the identity passed to the reveal callback independently of selection.
    private func pick(_ variant: String) throws {
        func pane() -> TerminalPaneChoice {
            TerminalPaneChoice(
                id: UUID(), title: "Deploy", folder: "~/work", position: "Left pane", status: nil,
                canReveal: true)
        }
        let first = pane()
        let other = pane()
        var revealed: [UUID] = []
        let picker = TerminalPanePicker(
            announce: { _, _ in },
            reveal: {
                revealed.append($0)
                return true
            })
        picker.resolveByTitle = variant == "sameTitle"
        let panel = try #require(picker.window)
        defer { panel.close() }
        let host = try AppKitHost(window: panel)
        defer { host.close() }
        try #require(picker.prepare([first, other], from: nil))
        let table = try host.byRole(.table, name: "Terminal panes").exactlyOne()
        let field = try host.searchField("Search panes")
        try field.focus()
        try field.typePrintableASCII("Deploy")
        func selection(_ index: Int) throws {
            let snapshot = try table.tableSnapshot
            let rows = snapshot.visibleRows.map(\.staticTexts)
            try #require(snapshot.nativeRowCount == 2 && snapshot.axRowCount == 2)
            try #require(rows.count == 2 && rows[0] == rows[1] && rows[0].contains("Deploy"))
            try #require(snapshot.nativeSelectedRowIndexes == IndexSet(integer: index))
            try #require(snapshot.axSelectedRowIndexes == IndexSet(integer: index))
        }
        try selection(0)
        picker.refresh([other, first])
        try selection(1)
        try #require(try field.isFocused)
        try #require(revealed.isEmpty)
        try host.pressKey(.return)
        try #require(!picker.isOpen && revealed.count == 1)
        try #require(try table.tableSnapshot.nativeRowCount == 0)
        try host.checkIsolation()
        let result = revealed == [first.id] ? "original" : (revealed == [other.id] ? "other" : "unknown")
        print("ATL picker \(variant) selected=0>1 reveals=\(revealed.count) \(result)")
    }

    // The menu probe always starts in another fixture, even after a refusal.
    private func offer(_ change: Change) async throws {
        let fixture = try HostedTerminal()
        defer { fixture.close() }
        let right = try await fixture.split()
        let window = try #require(fixture.window as? TerminalWindow)
        window.interceptFind = change == .window
        let handled = try right.element.performFocusedWindowKeyEquivalent(command: "f")
        let outcome = handled ? "handled" : "declined"
        try #require(try right.element.isFocused)
        try #require(try fixture.host.byRole(.textField, name: "Find in Terminal").all().isEmpty)
        try fixture.host.checkIsolation()
        print("ATL \(change.rawValue) window \(outcome) offers=\(window.findOffers)")
    }

    private func edit(_ change: Change, pinned: Bool) async throws {
        let fixture = try HostedTerminal()
        defer { fixture.close() }
        try await fixture.waitForOutput("latest line")
        let left = fixture.left
        let right = try await fixture.split()
        let window = try #require(fixture.window as? TerminalWindow)
        window.interceptFind = change == .window
        if change == .dismissal { window.dismissTo = left.terminal }
        let field = try fixture.openFind()
        try #require(try left.element.geometry.frame.maxX < field.geometry.frame.minX)
        try field.typePrintableASCII("zzzz")
        try #require(try fixture.host.searchField("Find in Terminal").atLookup.value == "zzzz")
        try fixture.dismissFind()
        try #require(window.findOffers == 0)
        let before = try focus(left, right)

        // Mirror the bytes at the existing session boundary. The producer
        // still receives every input exactly once. Only the fault moves focus.
        let sendLeft = try #require(left.terminal.onInput)
        let sendRight = try #require(right.terminal.onInput)
        var inputs: [String] = []
        left.terminal.onInput = { input in
            inputs.append("L" + String(decoding: input.encoded(), as: UTF8.self))
            sendLeft(input)
            if change == .transfer && inputs.count == 2 {
                window.makeFirstResponder(right.terminal)
            }
        }
        right.terminal.onInput = { input in
            inputs.append("R" + String(decoding: input.encoded(), as: UTF8.self))
            sendRight(input)
            if change == .transfer && inputs.count == 1 {
                window.makeFirstResponder(left.terminal)
            }
        }
        var stopped = false
        do {
            if pinned {
                try right.element.typePrintableASCII("abc")
            } else {
                try fixture.host.typePrintableASCII("abc")
            }
        } catch let error as AppKitTestError where error.reason == .noFocus {
            stopped = true
        }
        left.terminal.onInput = sendLeft
        right.terminal.onInput = sendRight
        let after = try focus(left, right)
        let route = pinned ? "element" : "host"
        let events = inputs.isEmpty ? "-" : inputs.joined()
        let details = "ATL \(change.rawValue) \(route) \(before)>\(after) \(events)"
        if stopped {
            try fixture.host.checkIsolation()
            print(details + " stopped")
            return
        }
        // Finish the first line without clicking or repairing focus. Switch
        // through the production command and obtain a reply from the other
        // process too. A stray byte there will prefix the second marker.
        try fixture.host.pressKey(.return)
        try await waitFor("first receipt") { !replies(left).isEmpty || !replies(right).isEmpty }
        try fixture.verify(
            "Focus Other Pane", in: "Window",
            shortcut: .init("O", keyCode: 31, modifiers: [.command, .shift])
        ) { try focus(left, right) != after }
        try fixture.host.typePrintableASCII("end")
        try fixture.host.pressKey(.return)
        try await waitFor("both receipts") {
            replies(left).contains("end") || replies(right).contains("end")
        }
        try fixture.host.checkIsolation()
        print(details + " L=\(replies(left)) R=\(replies(right))")
    }

    private func focus(_ left: HostedPane, _ right: HostedPane) throws -> String {
        let original = try right.element.isFocused
        try #require(try left.element.isFocused != original)
        return original ? "R" : "L"
    }

    private func replies(_ pane: HostedPane) -> String {
        let prefix = "fixture received "
        return pane.output.components(separatedBy: "\n").filter { $0.hasPrefix(prefix) }
            .map { String($0.dropFirst(prefix.count)) }.joined(separator: "|")
    }
}
