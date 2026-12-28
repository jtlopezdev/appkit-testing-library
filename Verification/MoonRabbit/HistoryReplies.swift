// SPDX-FileCopyrightText: 2026 AppKitTesting contributors
// SPDX-License-Identifier: MPL-2.0

import AppKit
import AppKitTesting
import Testing

@testable import MoonRabbit

extension ReplyStudy {
    private enum History: String, CaseIterable {
        case control, move, checkMove, replace, checkReplace, checkReturn, countReturn

        var moves: Bool { self == .move || self == .checkMove }
        var replaces: Bool { self == .replace || self == .checkReplace }
        var returns: Bool { self == .checkReturn || self == .countReturn }
    }

    func historyScenarios() async throws {
        for change in History.allCases { try await history(change) }
    }

    // Enough history for native worker admission. Do not replace findSource
    // or wrap commit here. Observe the real edit when the match scrolls in.
    private func history(_ change: History) async throws {
        let fixture = try HostedTerminal(
            setup: "echo qneedle; /usr/bin/jot 3200; echo 'latest line ready'")
        defer { fixture.close() }
        try await fixture.waitForOutput("latest line ready")
        let right = try await fixture.split()
        let host = fixture.host
        try await host.waitUntil("live tail", timeout: .seconds(8)) {
            right.output.contains("latest line ready")
        }
        let view = right.terminal
        let session = try #require(view.fileSession)
        let window = try #require(fixture.window as? TerminalWindow)
        let field = try fixture.openFind()
        let editor = try #require(window.firstResponder as? NSTextView)
        let client = try #require(editor.delegate as? NSTextField)
        let worker = try #require(view.liveFind?.worker)
        let replacement = PrismSession(frame: view.frame)
        defer {
            view.fileSession = session
            replacement.close()
        }
        let evidence = FindEvidence(worker, session: session, replacement: replacement)
        defer { evidence.stop() }
        let releases = try ReplyQueue<Int, Void>(in: host)
        let gate = ReplyResultGate()
        var retired: [Bool] = []
        worker.studyHold = { await gate.enter(releases) }
        worker.studyRetire = { retired.append($0) }
        worker.checkAgain = [.checkMove, .checkReplace, .checkReturn, .countReturn].contains(change)
        worker.countChanges = change == .countReturn
        defer {
            worker.studyHold = nil
            worker.studyRetire = nil
            gate.finish()
        }
        let watch = try field.watchFocus { view.fileSession }
        let changed = window.onFirstResponderChanged
        window.onFirstResponderChanged = { [weak watch] responder in
            watch?.sample()
            changed?(responder)
        }
        defer { window.onFirstResponderChanged = changed }
        try field.typePrintableASCII("q")
        try await host.waitUntil("computed scroll target", timeout: .seconds(8)) {
            releases.pendingIndices == [0]
        }
        try watch.verify()
        try #require(!session.isScrolledBack && !right.output.contains("qneedle"))
        try #require(view.selectedPlainText == nil && retired.isEmpty)

        let storage = try #require(view.textStorage)
        var edits = 0
        let onEdit: @MainActor @Sendable () -> Void = {
            guard storage.editedMask.contains(.editedCharacters), storage.string.contains("qneedle")
            else { return }
            edits += 1
            #expect(view.restoringSelection && retired.isEmpty)
            guard edits == 1 else { return }
            if change.moves || change.returns {
                #expect(window.makeFirstResponder(fixture.left.terminal))
                #expect(window.firstResponder === fixture.left.terminal)
                if change.returns { #expect(window.makeFirstResponder(client)) }
            } else if change.replaces {
                view.fileSession = replacement
            }
        }
        let observer = NotificationCenter.default.addObserver(
            forName: NSTextStorage.didProcessEditingNotification, object: storage, queue: nil
        ) { _ in
            MainActor.assumeIsolated { onEdit() }
        }
        defer { NotificationCenter.default.removeObserver(observer) }
        try releases.respond(to: 0, with: ())
        try await host.waitUntil("scroll worker retirement", timeout: .seconds(8)) { !retired.isEmpty }
        try #require(edits == 1 && retired == [false] && !worker.pending)
        try #require(releases.deliveryOrder == [0])
        let state: String
        do {
            try watch.verify()
            state = "same"
        } catch let failure as AppKitTestError where failure.reason == .noFocus {
            state = "lost"
        } catch let failure as AppKitTestError where failure.reason == .stale {
            state = "stale"
        }
        if change.moves {
            try #require(try fixture.left.element.isFocused)
        } else {
            try #require(try field.isFocused)
            try #require(window.firstResponder === editor)
        }
        try #require(view.fileSession === (change.replaces ? replacement : session))
        try #require(!fixture.left.output.contains("qneedle"))
        try #require(try host.searchField("Find in Terminal").atLookup.value == "q")
        let page = session.isScrolledBack && right.output.contains("qneedle") ? "history" : "other"
        let selection = view.selectedPlainText ?? "-"
        try #require(["-", "q"].contains(selection))
        try host.checkIsolation()
        print("ATL textKit \(change.rawValue) \(state) \(page) \(selection) \(evidence.report(in: view))")
    }
}
