// SPDX-FileCopyrightText: 2026 AppKitTesting contributors
// SPDX-License-Identifier: MPL-2.0

import AppKit
import AppKitTesting
import Testing

@testable import MoonRabbit

@MainActor
@Suite(.serialized)
struct ReplyStudy {
    @Test func scenarios() async throws {
        for characters in ["s", "S"] { try await originalBinding(characters) }
        for variant in ["snapshots", "latest", "restored"] {
            if variant != "restored" { try await export(variant, order: [0, 1]) }
            try await export(variant, order: [1, 0])
        }
        try await export("failed", order: [1, 0])
        try await findScenarios()
    }

    // One offer per fixture. Keep refusals separate from the destination
    // study below, where only the menu item's spelling changes.
    private func originalBinding(_ characters: String) async throws {
        let fixture = try HostedTerminal()
        defer { fixture.close() }
        let right = try await fixture.split()
        let exports = fixture.application.scrollbackExports
        let replies = try ReplyQueue<Int, URL?>(in: fixture.host)
        exports.studyChooser = { _, _, reply in replies.capture(0, reply: reply) }
        defer { exports.studyChooser = nil }
        let shortcut = PreparedWindow.Shortcut(
            "S", keyCode: 1, modifiers: [.command, .shift], characters: characters)
        let result: String
        do {
            try fixture.verify("Export Scrollback…", in: "File", shortcut: shortcut) {
                replies.pendingIndices == [0]
            }
            try replies.respond(to: 0, with: nil)
            result = "dispatched"
        } catch PreparedWindow.Failure.effectMissing(handled: false) {
            try #require(replies.requests.isEmpty)
            result = "declined"
        }
        try #require(try right.element.isFocused)
        try fixture.host.checkIsolation()
        print("ATL binding \(characters) \(result)")
    }

    private func export(_ variant: String, order: [Int]) async throws {
        let fixture = try HostedTerminal()
        defer { fixture.close() }
        let host = fixture.host
        let left = fixture.left
        try await fixture.waitForOutput("latest line")
        let right = try await fixture.split()
        let manager = FileManager.default
        let directory = manager.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try manager.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? manager.removeItem(at: directory) }
        let failFirst = variant == "failed"
        let files = [failFirst ? "absent/first" : "first", "second"].map {
            directory.appendingPathComponent($0)
        }

        let exports = fixture.application.scrollbackExports
        let replies = try ReplyQueue<Int, URL?>(in: host)
        var written: [URL] = []
        exports.reuseLatest = variant == "latest"
        exports.studyFinished = { written.append($0) }
        exports.studyChooser = { window, previous, reply in
            #expect(window === fixture.window && previous == nil)
            replies.capture(replies.requests.count, reply: reply)
        }
        defer {
            exports.studyChooser = nil
            exports.studyFinished = nil
        }

        // Reconstruct the two unwrapped lines and every blank row from the
        // shell fixture and the request-time grid. Never ask the exporter
        // for our expected bytes or read today's transcript at reply time.
        var expected: [String: Data] = [:]
        func request(_ index: Int, _ pane: HostedPane, _ command: String) throws {
            let rows = pane.terminal.rows
            let receipt = "fixture received " + command
            try #require(rows >= 3 && pane.terminal.columns > receipt.count)
            let text = "latest line\n" + receipt + String(repeating: "\n", count: rows - 1)
            expected[command] = Data(text.utf8)
            let app = fixture.application
            let menu = app.makeMenu(windowMenu: app.makeWindowMenu())
            let item = try #require(
                menu.item(withTitle: "File")?.submenu?.item(withTitle: "Export Scrollback…"))
            try #require(item.keyEquivalent == "s" && item.keyEquivalentModifierMask == [.command, .shift])
            item.keyEquivalent = "S"
            try fixture.prepared.verify(
                .init("S", keyCode: 1, modifiers: [.command, .shift]), in: menu, item: item, target: app
            ) { replies.pendingIndices == Array(0...index) }
        }

        try await fixture.submit("right", to: right, expecting: ["right"])
        try request(0, right, "right")
        try fixture.switchToLeft()
        try await fixture.submit("left", to: left, expecting: ["left"])
        try request(1, left, "left")
        try await fixture.submit("later", to: left, expecting: ["left", "later"])
        let focus = try left.element.watchFocus { left.terminal.fileSession }
        try #require(written.isEmpty)
        for index in order {
            try replies.respond(to: index, with: files[index])
            try focus.verify()
        }
        // A failure can outlive the chooser. Only the write callback can
        // complete now, even if the caller has already begun teardown.
        exports.studyChooser = nil
        try await host.waitUntil("both write callbacks", timeout: .seconds(5)) { written.count >= 2 }
        try #require(written == order.map { files[$0] })
        try #require(replies.pendingIndices.isEmpty && replies.deliveryOrder == order)
        try #require(exports.failedWriteCount == (failFirst ? 1 : 0))
        try focus.verify()
        let contents = try files.map { url in
            if failFirst && url == files[0] {
                try #require(!manager.fileExists(atPath: url.path))
                return "missing"
            }
            let bytes = try Data(contentsOf: url)
            return expected.first(where: { $0.value == bytes })?.key ?? "corrupt"
        }
        try host.checkIsolation()
        print("ATL \(variant) \(order.map(String.init).joined()) \(contents.joined(separator: " "))")
    }
}
