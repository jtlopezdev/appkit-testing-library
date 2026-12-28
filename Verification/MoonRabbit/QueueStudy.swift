// SPDX-FileCopyrightText: 2026 AppKitTesting contributors
// SPDX-License-Identifier: MPL-2.0

import AppKit
import AppKitTesting
import Testing

@testable import MoonRabbit

@MainActor
@Suite(.serialized)
struct QueueStudy {
    private enum Change: String, CaseIterable {
        case stable, focus, session, paneStable, paneFocus

        var fromPane: Bool { self == .paneStable || self == .paneFocus }
    }

    @Test func navigation() async throws {
        for change in Change.allCases { try await next(change) }
        try await changedOutput()
    }

    // Queue a real Find Next while a completed projection is suspended.
    // Then reopen Find after the worker is idle. A leaked direction can
    // silently consume the second match of the new search.
    private func next(_ change: Change) async throws {
        let fixture = try HostedTerminal(
            setup: "echo qneedle; echo qagain; /usr/bin/jot 3200; echo 'latest line ready'")
        defer { fixture.close() }
        try await fixture.waitForOutput("latest line ready")
        let pane = try await fixture.split()
        let host = fixture.host
        try await host.waitUntil("tail", timeout: .seconds(8)) { pane.output.contains("latest line ready") }
        let view = pane.terminal
        let original = try #require(view.fileSession)
        let window = try #require(fixture.window as? TerminalWindow)
        let field = try fixture.openFind()
        let editor = try #require(window.firstResponder as? NSTextView)
        let client = try #require(editor.delegate as? NSTextField)
        if change.fromPane {
            // Seed only the fixture's private Find pasteboard. Invoke Find
            // Next while the bar is dismissed and the pane has focus.
            try fixture.dismissFind()
            try #require(try pane.element.isFocused)
            fixture.find.clearContents()
            try #require(fixture.find.setString("q", forType: .string))
        }
        let worker = try #require(view.liveFind?.worker)
        let replacement = PrismSession(frame: view.frame)
        defer {
            view.fileSession = original
            replacement.close()
        }
        let evidence = FindEvidence(worker, session: original, replacement: replacement)
        defer { evidence.stop() }
        let recipient = change.fromPane ? pane.element : field
        let watch = try recipient.watchFocus { view.fileSession }
        let prior = window.onFirstResponderChanged
        window.onFirstResponderChanged = { [weak watch] responder in
            watch?.sample()
            prior?(responder)
        }
        defer { window.onFirstResponderChanged = prior }
        let gate = ReplyResultGate()
        let releases = try ReplyQueue<Int, Void>(in: host)
        var retired: [Bool] = []
        worker.studyHold = { await gate.enter(releases) }
        worker.studyRetire = { retired.append($0) }
        defer {
            worker.studyHold = nil
            worker.studyRetire = nil
            gate.finish()
        }
        func commandG(queued: Int) throws {
            try fixture.verify("Find Next", in: "Find", shortcut: .init("g", keyCode: 5)) {
                worker.pending && worker.studyNumber == 1 && worker.studyQueued == queued
            }
        }
        if change.fromPane {
            try commandG(queued: 0)
        } else {
            try field.typePrintableASCII("q")
        }
        try await host.waitUntil("computed result", timeout: .seconds(8)) { releases.pendingIndices == [0] }
        worker.studyHold = nil
        try watch.verify()
        try #require(worker.pending && worker.studyQueued == 0 && worker.studyNumber == 1)
        if change.fromPane {
            try commandG(queued: 1)
        } else {
            try host.pressKey(.return)
        }
        try watch.verify()
        try #require(worker.studyQueued == 1 && worker.studyNumber == 1 && retired.isEmpty)
        try #require(!original.isScrolledBack && !pane.output.contains("qneedle"))

        let storage = try #require(view.textStorage)
        var changes = 0
        let duringEdit: @MainActor @Sendable () -> Void = {
            guard storage.editedMask.contains(.editedCharacters), storage.string.contains("qneedle"),
                changes == 0
            else { return }
            changes += 1
            #expect(view.restoringSelection && retired.isEmpty && !worker.pending && worker.studyQueued == 1)
            #expect(original.isScrolledBack)
            switch change {
            case .stable, .paneStable: break
            case .focus, .paneFocus:
                #expect(window.makeFirstResponder(fixture.left.terminal))
                #expect(window.firstResponder === fixture.left.terminal)
                let destination: NSResponder = change.fromPane ? view : client
                #expect(window.makeFirstResponder(destination))
            case .session:
                view.fileSession = replacement
                watch.sample()
                view.fileSession = original
            }
        }
        let center = NotificationCenter.default
        let token = center.addObserver(
            forName: NSTextStorage.didProcessEditingNotification, object: storage, queue: nil
        ) { _ in
            MainActor.assumeIsolated { duringEdit() }
        }
        defer { center.removeObserver(token) }
        try releases.respond(to: 0, with: ())
        try await host.waitUntil("first retirement", timeout: .seconds(8)) {
            !retired.isEmpty && !worker.pending
        }
        try #require(changes == 1 && !retired.contains(true) && releases.deliveryOrder == [0])
        if change.fromPane {
            try #require(window.firstResponder === view)
        } else {
            try #require(window.firstResponder === editor && editor.delegate === client)
        }
        try #require(
            view.fileSession === original && original.isScrolledBack
                && pane.output.hasPrefix("qneedle\nqagain"))
        try #require(try recipient.isFocused)
        let state: String
        do {
            try watch.verify()
            state = "same"
        } catch let failure as AppKitTestError {
            state = failure.reason.rawValue
        }
        let first = "retired=\(retired.count) queued=\(worker.studyQueued) \(evidence.report(in: view))"
        print("ATL queue \(change.rawValue) \(state) history clears=\(worker.studyStarts) \(first)")

        let before = retired.count
        let renewed = try fixture.openFind()
        try await host.waitUntil("next Find completed", timeout: .seconds(8)) {
            retired.count > before && !worker.pending
        }
        try #require(!retired.contains(true) && worker.studyQueued == 0)
        try #require(try renewed.isFocused && view.fileSession === original)
        try #require(try host.searchField("Find in Terminal").atLookup.value == "q")
        try #require(view.selectedPlainText == "q" && fixture.left.terminal.selectedPlainText == nil)
        try host.checkIsolation()
        let end = "retired=\(retired.count) \(evidence.report(in: view))"
        print("ATL renewed \(change.rawValue) clears=\(worker.studyStarts) \(end)")
    }
}
