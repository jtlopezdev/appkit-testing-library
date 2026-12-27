// SPDX-FileCopyrightText: 2026 AppKitTesting contributors
// SPDX-License-Identifier: MPL-2.0

import AppKit
import AppKitTesting
import Testing

@testable import MoonRabbit

// Separate records for the source's returned decision and the actual AppKit
// setter. A cancelled job can reapply the exact range already on screen.
@MainActor
final class FindEvidence {
    private var decisions: [String] = []
    private var installs: [String] = []
    private let worker: PrismFindWorker

    init(_ worker: PrismFindWorker, session: PrismSession, replacement: PrismSession) {
        self.worker = worker
        worker.studyDecision = { [weak self] number, retrying, decision in
            let outcome: String
            switch decision {
            case .apply: outcome = "apply"
            case .busy: outcome = "busy"
            case .retry: outcome = "retry"
            case nil: outcome = "nil"
            }
            self?.decisions.append("\(number)\(retrying ? "r" : ""):\(outcome)")
        }
        worker.studyInstalled = { [weak self] number, range, client in
            let owner = client === session ? "original" : (client === replacement ? "replacement" : "other")
            self?.installs.append("\(number):\(range.location)+\(range.length):\(owner)")
        }
    }

    func stop() {
        worker.studyDecision = nil
        worker.studyInstalled = nil
    }

    func report(in view: PrismTerminalView) -> String {
        let range = view.selectedRange()
        let final = range.length > 0 ? "\(range.location)+\(range.length)" : "-"
        func list(_ items: [String]) -> String { items.isEmpty ? "-" : items.joined(separator: ",") }
        return "decisions=\(list(decisions)) installs=\(list(installs)) final=\(final)"
    }
}

extension ReplyStudy {
    private enum Change: String, CaseIterable {
        case control, faster, allowFaster, sameQuery, allowCancelled, dismiss, allowDismiss, reopen,
            allowReopen
        case replace, skipSession, rebind, moveDuringCommit, replaceDuringCommit, returnDuringCommit
        case checkMove, checkReplace, checkReturn, countEveryCancel
        case countReturn, countRebind, countSameQuery, countControl
        case restored

        var moves: Bool { self == .moveDuringCommit || self == .checkMove }
        var differentQuery: Bool { self == .faster || self == .allowFaster }
        var dismissed: Bool { self == .dismiss || self == .allowDismiss }
        var replaces: Bool { self == .replaceDuringCommit || self == .checkReplace }
        var returns: Bool { [.returnDuringCommit, .checkReturn, .countReturn].contains(self) }
    }

    func findScenarios() async throws {
        for change in Change.allCases { try await search(change) }
        try await historyScenarios()
    }

    private func search(_ change: Change) async throws {
        let fixture = try HostedTerminal()
        defer { fixture.close() }
        try await fixture.waitForOutput("latest line")
        let right = try await fixture.split()
        let host = fixture.host
        let view = right.terminal
        let session = try #require(view.fileSession)
        let window = try #require(fixture.window as? TerminalWindow)
        let field = try fixture.openFind()
        let editor = try #require(window.firstResponder)
        let client = try #require((editor as? NSTextView)?.delegate as? NSTextField)
        let worker = try #require(view.liveFind?.worker)
        let watch = try field.watchFocus { view.fileSession }
        let changed = window.onFirstResponderChanged
        window.onFirstResponderChanged = { [weak watch] responder in
            watch?.sample()
            changed?(responder)
        }
        defer { window.onFirstResponderChanged = changed }

        let replacement = PrismSession(frame: view.frame)
        defer {
            view.fileSession = session
            replacement.close()
        }
        let releases = try ReplyQueue<Int, Void>(in: host)
        let evidence = FindEvidence(worker, session: session, replacement: replacement)
        defer { evidence.stop() }
        let gate = ReplyResultGate()
        var retired: [Bool] = []
        worker.studyHold = { await gate.enter(releases) }
        worker.studyRetire = { retired.append($0) }
        worker.allowCancelled = [.allowFaster, .allowCancelled, .allowDismiss, .allowReopen, .countSameQuery]
            .contains(change)
        worker.skipSession = change == .skipSession
        worker.countEveryCancel = change == .countEveryCancel
        worker.countChanges = [.countEveryCancel, .countReturn, .countRebind, .countSameQuery, .countControl]
            .contains(change)
        worker.checkAgain = [.checkMove, .checkReplace, .checkReturn].contains(change) || worker.countChanges

        let read = view.findSource
        var issued = 0
        var commits: [Int] = []
        view.findSource = {
            guard let source = read() else { return nil }
            issued += 1
            let number = issued
            return PrismFindSource(
                cells: number == 1 ? 1_000_000 : source.cells,
                page: source.page, document: source.document,
                commit: { scroll, retrying in
                    commits.append(number)
                    let decision = source.commit(scroll, retrying)
                    if change.moves || change.returns {
                        #expect(window.makeFirstResponder(fixture.left.terminal))
                        #expect(window.firstResponder === fixture.left.terminal)
                        if change.returns { #expect(window.makeFirstResponder(client)) }
                    }
                    if change.replaces { view.fileSession = replacement }
                    return decision
                })
        }
        defer {
            view.findSource = read
            worker.studyHold = nil
            worker.studyRetire = nil
            gate.finish()
        }

        try field.typePrintableASCII("l")
        try await host.waitUntil("computed search result", timeout: .seconds(5)) {
            releases.pendingIndices == [0]
        }
        try #require(issued == 1 && commits.isEmpty && retired.isEmpty)
        try #require(view.selectedPlainText == nil)
        try watch.verify()
        switch change {
        case .faster, .allowFaster, .sameQuery, .allowCancelled, .countSameQuery:
            try field.typePrintableASCII("i")
            try #require(view.selectedPlainText == "li")
            if !change.differentQuery { try host.pressKey(.delete) }
        case .dismiss, .allowDismiss, .reopen, .allowReopen:
            try fixture.dismissFind()
            try #require(try right.element.isFocused)
            if !change.dismissed {
                _ = try fixture.openFind()
                try #require(try field.isFocused)
                try #require(window.firstResponder === editor)
            }
        case .replace, .skipSession, .rebind, .countRebind:
            view.fileSession = replacement
            watch.sample()
            if change == .rebind || change == .countRebind { view.fileSession = session }
        default: break
        }

        let before = commits
        try releases.respond(to: 0, with: ())
        try await host.waitUntil("worker retirement", timeout: .seconds(5)) { !retired.isEmpty }
        try #require(retired.count == 1 && !worker.pending && releases.deliveryOrder == [0])
        try #require(commits.filter { $0 != 1 } == before && issued == before.count + 1)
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
        } else if change.dismissed {
            try #require(try right.element.isFocused)
        } else {
            try #require(try field.isFocused)
            try #require(window.firstResponder === editor)
        }
        if !change.dismissed {
            let current = try host.searchField("Find in Terminal").atLookup.value
            try #require(current == (change.differentQuery ? "li" : "l"))
        }
        let rebound = [.skipSession, .replace].contains(change) || change.replaces
        try #require(view.fileSession === (rebound ? replacement : session))
        try #require(fixture.left.terminal.selectedPlainText == nil)
        let selection = view.selectedPlainText ?? "-"
        try #require(["-", "l", "li"].contains(selection))
        try host.checkIsolation()
        let order = commits.isEmpty ? "-" : commits.map(String.init).joined()
        let retirement = retired[0] ? "cancelled" : "live"
        print(
            "ATL \(change.rawValue) \(state) \(retirement) \(order) \(selection) \(evidence.report(in: view))"
        )
    }
}

// Hold a completed result without blocking an executor, replacing the task
// or throwing on cancellation. Teardown unconditionally frees the worker,
// including when the test fails before it can deliver the queued reply.
@MainActor
final class ReplyResultGate {
    private var waiting: CheckedContinuation<Void, Never>?
    private var closed = false

    func enter(_ releases: ReplyQueue<Int, Void>) async {
        guard !closed, waiting == nil else {
            Issue.record("Unexpected second worker")
            return
        }
        await withCheckedContinuation { continuation in
            waiting = continuation
            releases.capture(1) { self.finish() }
        }
    }

    func finish() {
        closed = true
        let continuation = waiting
        waiting = nil
        continuation?.resume()
    }
}
