// SPDX-FileCopyrightText: 2026 AppKitTesting contributors
// SPDX-License-Identifier: MPL-2.0

import AppKit
import AppKitTesting
import Testing

@testable import MoonRabbit

@MainActor
@Suite(.serialized)
struct SelectionStudy {
    @Test func scenarios() async throws {
        let paints = [
            ("stable", "A"), ("selected", "B"), ("storage", "B"), ("will", "B"), ("did", "B"),
            ("stored", "B"), ("read", "B"), ("back", "A"), ("tracking", "B"), ("nested", "J"),
            ("native", "K"), ("multiple", "M"), ("hard", "H"), ("caret", "C"),
            ("separator", "S"), ("leading", "L"), ("trailing", "T"),
            ("decomposed", "D"), ("angstrom", "U"), ("line", "P"),
        ]
        for (when, target) in paints { try await repaint(when, target: target) }
        for change in Change.allCases { try await search(change) }
    }

    private func repaint(_ when: String, target: String) async throws {
        let fixture = try HostedTerminal(setup: SelectionPage.command)
        defer { fixture.close() }
        try await SelectionPage.waitForTail(fixture)
        let pane = fixture.left
        let view = pane.terminal
        let page = try SelectionPage(pane)
        let session = try #require(view.fileSession)
        let storage = try #require(view.textStorage)
        let watch = try pane.element.watchFocus { view.fileSession }
        try page.select("A", in: view)
        let reference = session.watchSelectedReference()
        try #require(reference(false))
        let ink = try #require(storage.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor)
        var trace: [String] = []
        var began = false
        var injected = false
        var nested = false
        var rangeReads = 0

        func intervene() throws {
            injected = true
            if ["read", "back", "tracking"].contains(when) {
                let original = try page.span("A").logical[0]
                let next = try page.span("B").native[0]
                view.studyRange = { raw in
                    rangeReads += 1
                    guard rangeReads == 3 else { return }
                    view.studyRange = nil
                    do {
                        try #require(raw == original)
                        if when == "tracking" {
                            view.setSelectedRange(next, affinity: .downstream, stillSelecting: true)
                            try #require(page.identify(view) == "B")
                        } else {
                            try page.select("B", in: view)
                        }
                        if when == "back" { try page.select("A", in: view) }
                    } catch { Issue.record(error) }
                }
                defer { view.studyRange = nil }
                do {
                    _ = try pane.element.textSelection
                    trace.append("accepted")
                } catch let failure as AppKitTestError {
                    trace.append(failure.reason.rawValue)
                }
                try #require(rangeReads == 3)
                if when == "tracking" {
                    try #require(page.identify(view) == "B")
                    view.setSelectedRange(next, affinity: .downstream, stillSelecting: false)
                }
            } else if when == "nested" {
                view.setAccessibilitySelectedTextRange(try page.span("B").logical[0])
                try #require(nested && page.identify(view) == target)
            } else {
                try page.select(target, in: view, native: when == "native" || when == "separator")
            }
            try watch.verify()
            trace.append("x" + page.identify(view))
        }

        let event: @MainActor @Sendable (String) -> Void = { kind in
            let current = page.identify(view)
            if kind == "selected" { began = true }
            if kind == "n" || began {
                trace.append(kind + current)
            }
            if kind == "n", when == "nested", current == "B", !nested {
                nested = true
                do { try page.select("J", in: view) } catch { Issue.record(error) }
            }
            guard began, when != "stable", !injected else { return }
            let phase = ["selected", "will", "did", "stored"].contains(when) ? when : "storage"
            if kind.hasSuffix(phase) {
                do { try intervene() } catch { Issue.record(error) }
            }
        }
        let processing: @MainActor @Sendable (String) -> Void = { kind in
            let mask = storage.editedMask
            #expect(mask.contains(.editedAttributes))
            event((mask.contains(.editedCharacters) ? "c" : "a") + kind)
        }
        let center = NotificationCenter.default
        let will = center.addObserver(
            forName: NSTextStorage.willProcessEditingNotification, object: storage, queue: nil
        ) { _ in MainActor.assumeIsolated { processing("will") } }
        let did = center.addObserver(
            forName: NSTextStorage.didProcessEditingNotification, object: storage, queue: nil
        ) { _ in MainActor.assumeIsolated { processing("did") } }
        let changed = center.addObserver(
            forName: NSTextView.didChangeSelectionNotification, object: view, queue: nil
        ) { _ in MainActor.assumeIsolated { event("n") } }
        view.studySelected = { event("selected") }
        view.studyStorage = { event("storage") }
        view.studyStored = { event("stored") }
        defer {
            for token in [will, did, changed] { center.removeObserver(token) }
            view.studySelected = nil
            view.studyStorage = nil
            view.studyStored = nil
            view.studyRange = nil
        }
        let isLight = view.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .aqua
        let opposite = try #require(NSAppearance(named: isLight ? .darkAqua : .aqua))
        view.appearance = opposite
        try #require(began && injected == (when != "stable"))
        let after = try #require(storage.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor)
        try #require(ink != after && view.textStorage === storage)
        try page.verify(in: pane)
        try watch.verify()
        let final = page.identify(view)
        try page.checkVisibleSelection(final, in: pane)
        print(
            "ATL paint \(when) \(final) reference=\(reference(false)) events=\(trace.joined(separator: ","))")
    }

    private enum Change: String, CaseIterable {
        case stable, queued, clear, pending, permission, decision, intent
        case native, multiple, back, notice, reassert
        case intentEdit, intentReturn, noticeEdit, noticeReturn
        case length, lengthEdit, miss, missNotice, missEdit
        var missQuery: Bool { [.miss, .missNotice, .missEdit].contains(self) }
        var edit: Bool { [.intentEdit, .noticeEdit, .lengthEdit].contains(self) }
        var replacement: Bool { edit || [.intentReturn, .noticeReturn, .missEdit].contains(self) }
        var waiting: Bool { [.queued, .notice, .reassert, .noticeEdit, .noticeReturn].contains(self) }
        var notified: Bool { [.notice, .reassert, .noticeEdit, .noticeReturn].contains(self) }
        var beforeWrite: Bool {
            [.intent, .native, .multiple, .back, .intentEdit, .intentReturn].contains(self)
        }
    }

    private func search(_ change: Change) async throws {
        let fixture = try HostedTerminal(setup: SelectionPage.command)
        defer { fixture.close() }
        try await SelectionPage.waitForTail(fixture)
        let pane = fixture.left
        let view = pane.terminal
        let host = fixture.host
        let session = try #require(view.fileSession)
        let field = try fixture.openFind()
        let watch = try field.watchFocus { view.fileSession }
        let page = try SelectionPage(pane)
        let worker = try #require(view.liveFind?.worker)
        let replies = try ReplyQueue<Int, Void>(in: host)
        let first = ReplyResultGate()
        let second = ReplyResultGate()
        var paused: [Int] = []
        var exits: [String] = []
        var trace: [String] = []
        var injected = false
        var started = false
        func enqueue() throws {
            let before = worker.studyQueued
            try host.pressKey(.return)
            try host.pressKey(.return)
            try #require(worker.pending && worker.studyQueued == before + 2)
            trace.append("keys\(before)+2")
        }
        func intervene() {
            guard !injected else { return }
            injected = true
            do {
                try watch.verify()
                try #require(view.presentation == page.presentation)
                switch change {
                case .native: try page.select("K", in: view, native: true)
                case .multiple: try page.select("M", in: view)
                case .reassert: try page.select("Q1", in: view)
                default: try page.select("B", in: view)
                }
                if change == .back { try page.select("0", in: view) }
                trace.append("x" + page.identify(view))
                if change.replacement {
                    if change == .missEdit {
                        try field.selectAllText()
                        try field.typePrintableASCII("q")
                    } else if change.edit {
                        try field.typePrintableASCII("z")
                    } else {
                        try host.pressKey(.return)
                    }
                    try #require(worker.pending && worker.studyNumber == 2)
                    try enqueue()
                    try #require(worker.studyNumber == 2)
                }
                try watch.verify()
            } catch { Issue.record(error) }
        }
        let changed: @MainActor @Sendable () -> Void = {
            let now = page.identify(view)
            trace.append("n" + now)
            if worker.studyClearing && change == .clear && worker.studyNumber == 1 { intervene() }
            if worker.studyFinishing == 1 && now == "Q1" && change.notified { intervene() }
            if worker.studyFinishing == 1 && now == "0" && [.missNotice, .missEdit].contains(change) {
                intervene()
            }
        }
        let center = NotificationCenter.default
        let selection = center.addObserver(
            forName: NSTextView.didChangeSelectionNotification, object: view, queue: nil
        ) { _ in MainActor.assumeIsolated { changed() } }
        let canCopy = view.canCopy
        view.canCopy = {
            if worker.studyFinishing == 1 && change == .permission { intervene() }
            return canCopy()
        }
        worker.studyPause = { number in
            if number <= 2 {
                paused.append(number)
                await (number == 1 ? first : second).enter(replies)
            }
        }
        worker.studyExit = { number, cancelled in
            exits.append("\(number)" + (cancelled ? "x" : ""))
        }
        worker.studyDecision = { number, retry, decision in
            #expect(!retry)
            trace.append("d\(number)" + (decision.map { String(describing: $0) } ?? "nil"))
            if number == 1 && change == .decision { intervene() }
            if number == 1 && [.length, .lengthEdit].contains(change) {
                view.studyLength = {
                    view.studyLength = nil
                    trace.append("length")
                    intervene()
                }
            }
        }
        worker.studyIntent = { number, range in
            let hit = page.spans.first { $0.value.native == [range] }?.key ?? "?"
            trace.append("i\(number)" + hit)
            if number == 1 && change.beforeWrite { intervene() }
        }
        worker.studyWrite = { number, returning in
            trace.append((returning ? "r" : "w") + "\(number)" + page.identify(view))
        }
        defer {
            center.removeObserver(selection)
            view.canCopy = canCopy
            view.studyLength = nil
            worker.studyPause = nil
            worker.studyExit = nil
            worker.studyDecision = nil
            worker.studyIntent = nil
            worker.studyWrite = nil
            first.finish()
            second.finish()
        }

        func record(_ phase: String) throws {
            try host.checkIsolation()
            try watch.verify()
            try #require(view.fileSession === session && session.terminal === view)
            try page.verify(in: pane)
            let value = try host.searchField("Find in Terminal").atLookup.value
            let query = change.edit ? "qz" : (change.missQuery && change != .missEdit ? "v" : "q")
            try #require(value == query)
            let selected = page.identify(view)
            try page.checkVisibleSelection(selected, in: pane)
            let position =
                view.liveFind?.studyPosition.map { saved in
                    page.spans.first { $0.value.native == [saved] }?.key ?? "?"
                } ?? "-"
            let bars = view.subviews.compactMap { $0 as? TerminalFindControls }
            let label = try #require(bars.first?.studyFeedback)
            let missing = !label.isHidden && label.stringValue == "No matches"
            try #require(bars.count == 1 && (missing || (label.isHidden && label.stringValue.isEmpty)))
            let feedback = missing ? "miss" : "-"
            let state = "pending=\(worker.pending) queued=\(worker.studyQueued)"
            let jobs = "jobs=\(worker.studyNumber) held=\(paused) exits=\(exits.joined(separator: ","))"
            print(
                "ATL \(phase) \(change.rawValue) \(selected) position=\(position) feedback=\(feedback) "
                    + "\(state) \(jobs) events=\(trace.joined(separator: ","))"
            )
        }
        try field.typePrintableASCII(change.missQuery ? "v" : "q")
        if worker.pending {
            started = true
            try await host.waitUntil("first result", timeout: .seconds(8)) { replies.pendingIndices == [0] }
            try #require(paused == [1] && worker.studyNumber == 1)
            if change.waiting { try enqueue() }
            if change == .pending { intervene() }
            try replies.respond(to: 0, with: ())
            try await host.waitUntil("first retirement", timeout: .seconds(8)) { exits.count == 1 }
        } else {
            try #require(change == .clear && injected && worker.studyNumber == 1 && paused.isEmpty)
        }
        try #require(injected == ![.queued, .stable, .miss].contains(change))
        if worker.studyNumber == 2 {
            try await host.waitUntil("next result", timeout: .seconds(8)) { replies.pendingIndices == [1] }
        }
        try record("first")
        if paused.count == 2 {
            try replies.respond(to: 1, with: ())
            try await host.waitUntil("later retirements", timeout: .seconds(8)) {
                exits.count == worker.studyNumber && !worker.pending
            }
        }
        try #require(
            !worker.pending && worker.studyQueued == 0 && replies.pendingIndices.isEmpty
                && replies.activeIndices.isEmpty)
        try #require(exits.count == (started ? worker.studyNumber : 0))
        try #require(
            replies.deliveryOrder == Array(paused.indices) && replies.returnOrder == replies.deliveryOrder)
        try record("end")
    }
}

@MainActor
@Suite(.serialized)
struct SelectionContinuityStudy {
    @Test func scenarios() async throws {
        for (name, target) in [
            ("stable", "A"), ("notified", "B"), ("wrapped", "B"), ("emoji", "K"),
            ("decomposed", "D"), ("multiple", "M"), ("separator", "S"), ("same", "A"),
        ] {
            try await SelectionStudy().continuity(name, target: target, keepAffinity: name == "stable")
            if name != "stable" {
                try await SelectionStudy().continuity(name, target: target, keepAffinity: true)
            }
        }
    }
}

extension SelectionStudy {
    // Keep three verdicts for one getter. Catch each refusal inside the
    // surrounding watch so an inner failure cannot stand in for an outer one.
    fileprivate func continuity(_ name: String, target: String, keepAffinity: Bool) async throws {
        let fixture = try HostedTerminal(setup: SelectionPage.command)
        defer { fixture.close() }
        try await SelectionPage.waitForTail(fixture)
        let pane = fixture.left
        let view = pane.terminal
        let session = try #require(view.fileSession)
        _ = try fixture.openFind()
        try fixture.dismissFind()
        let worker = try #require(view.liveFind?.worker)
        let page = try SelectionPage(pane)
        try page.select("A", in: view)
        let original = try pane.element.textSelection
        try #require(original.nativeAffinity == .upstream && view.selectionAffinity == .upstream)
        let affinity: NSSelectionAffinity = keepAffinity ? .upstream : .downstream
        let range = try page.span("A").native[0]
        let proposed = try page.span(target).native.map { NSValue(range: $0) }
        let valid = session.watchSelectedReference()
        try #require(valid(false))
        let focus = try pane.element.watchFocus { view.fileSession }
        let reference = try pane.element.watchFocus { view.selectedReferenceWatch }
        let epoch = worker.generation
        let owner = try pane.element.watchFocus {
            worker.generation == epoch ? view.fileSession : nil
        }

        var events: [String] = []
        let changed: @MainActor @Sendable () -> Void = { events.append("n" + page.identify(view)) }
        let center = NotificationCenter.default
        let token = center.addObserver(
            forName: NSTextView.didChangeSelectionNotification, object: view, queue: nil
        ) { _ in MainActor.assumeIsolated { changed() } }
        defer {
            center.removeObserver(token)
            view.studyRange = nil
        }
        var reads = 0
        let tracking = name != "stable" && name != "notified"
        view.studyRange = { reported in
            reads += 1
            guard reads == 3 else { return }
            view.studyRange = nil
            #expect(reported == original.range)
            guard name != "stable" else { return }
            view.setSelectedRanges(proposed, affinity: affinity, stillSelecting: tracking)
            events.append("x" + page.identify(view))
            if target != "A" {
                view.setSelectedRange(range, affinity: affinity, stillSelecting: tracking)
                events.append("x" + page.identify(view))
            }
        }
        func status(_ observe: () throws -> Void) throws -> String {
            do {
                try observe()
                return "ok"
            } catch let failure as AppKitTestError {
                return failure.reason.rawValue
            }
        }
        var raw = "-"
        var span = "-"
        let request = try status {
            try owner.read {
                span = try status {
                    try reference.read {
                        raw = try status {
                            let reading = try pane.element.textSelection
                            try #require(reading == original)
                        }
                    }
                }
            }
        }
        try #require(reads == 3 && view.studyRange == nil)
        try focus.verify()
        try #require(page.identify(view) == "A" && !worker.pending && worker.studyQueued == 0)
        try #require(view.selectionAffinity == affinity)
        let delta = worker.generation &- epoch
        let retained = valid(false)
        events.append("returned")
        if tracking { view.setSelectedRange(range, affinity: affinity, stillSelecting: false) }
        try page.verify(in: pane)
        try focus.verify()
        let final = try pane.element.textSelection
        try #require(page.identify(view) == "A" && final.range == original.range)
        try #require(final.text.utf16.elementsEqual(original.text.utf16))
        try #require(final.nativeAffinity == affinity && (final == original) == keepAffinity)
        let side = view.selectionAffinity == .upstream ? "up" : "down"
        print(
            "ATL continuity \(name) affinity=\(side) raw=\(raw) span=\(span) owner=\(request) valid=\(retained) "
                + "delta=\(delta) events=\(events.joined(separator: ","))"
        )
    }
}
