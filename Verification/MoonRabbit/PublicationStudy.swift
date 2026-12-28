// SPDX-FileCopyrightText: 2026 AppKitTesting contributors
// SPDX-License-Identifier: MPL-2.0

import AppKit
import AppKitTesting
import Testing

@testable import MoonRabbit

/// Optional observation of the same edit in the separate delegate experiment.
@MainActor
protocol TextProcessingProbe {
    var label: String { get }
    func beforeObservers(
        _ view: PrismTerminalView, storage: NSTextStorage, record: @escaping (String, String) -> Void
    ) throws
    func afterObservers()
    func check() throws
    func close()
}

@MainActor
@Suite(.serialized)
struct PublicationStudy {
    enum Change: String, CaseIterable {
        case stable, permissionFocus, permissionEdit
        case paintFocus, paintSession, paintEdit, paintSame, paintRead, paintReadSession, paintReadEdit
        case paintIntake, paintIntakeEdit
        case selectionFocus, selectionEdit, storageFocus, storageEdit, storageReadPage
        case storageIntake, storageIntakeEdit
        case willFocus, didFocus, willRead, storedEdit
        case paintPage, storedPage, storageDeny
        case willEdit, willSame, willIntake, willIntakeEdit

        var page: Bool { self == .paintPage || self == .storedPage || self == .storageReadPage }
        var duringWill: Bool { [.willEdit, .willSame, .willIntake, .willIntakeEdit].contains(self) }
        var retries: Bool { [.paintIntake, .storageIntake, .willIntake].contains(self) }
        var emits: Bool { retries || [.paintIntakeEdit, .storageIntakeEdit, .willIntakeEdit].contains(self) }
        var edits: Bool {
            [
                .permissionEdit, .paintEdit, .paintReadEdit, .paintIntakeEdit, .selectionEdit, .storageEdit,
                .storageIntakeEdit, .storedEdit, .willEdit, .willIntakeEdit,
            ].contains(self)
        }
        var repeatSearch: Bool { self == .paintSame || self == .willSame }
        var queued: Bool { edits || repeatSearch || retries }
    }

    @Test func scenarios() async throws {
        for change in Change.allCases where !change.duringWill { try await inspect(change) }
    }

    func inspect(
        _ change: Change, probe: (any TextProcessingProbe)? = nil,
        tracking attempt: (@MainActor (PrismTerminalView) -> AnyObject?)? = nil
    ) async throws {
        let name = (probe.map { $0.label + " " } ?? "") + change.rawValue
        let pipe = change.emits ? try OutputStep() : nil
        defer { pipe?.close() }
        let fixture = try HostedTerminal(historyThen: pipe?.command ?? "")
        defer { fixture.close() }
        try await fixture.waitForOutput("ready-tail")
        let host = fixture.host
        let pane = change.emits ? fixture.left : try await fixture.split()
        try await host.waitUntil("ready tail", timeout: .seconds(8)) { pane.output.contains("ready-tail") }
        let window = try #require(fixture.window as? TerminalWindow)
        let view = pane.terminal
        let session = try #require(view.fileSession)
        let storage = try #require(view.textStorage)
        let pages = try ExpectedPages(rows: view.rows)
        let updated = try ExpectedPages(rows: view.rows, appended: true)
        let transcript = change.emits ? updated.transcript : pages.transcript
        let field = try fixture.openFind()
        let editor = try #require(window.firstResponder as? NSTextView)
        let client = try #require(editor.delegate as? NSTextField)
        let worker = try #require(view.liveFind?.worker)
        let watch = try field.watchFocus { view.fileSession }
        let changed = window.onFirstResponderChanged
        window.onFirstResponderChanged = { [weak watch] responder in
            watch?.sample()
            changed?(responder)
        }
        defer { window.onFirstResponderChanged = changed }

        let first = ReplyResultGate()
        let second = ReplyResultGate()
        let replies = try ReplyQueue<Int, Void>(in: host)
        var retired: [Int] = []
        var decisions: [String] = []
        var held: [Int] = []
        var attempts: [String] = []
        var returned: [String] = []
        var notifications: [String] = []
        var events: [String] = []
        var injected = false
        var intake: UInt64 = 0
        let initial = session.sampleForFind()
        try #require(initial.0.export() == pages.transcript && pages.name(initial.0) == "T")

        func page(_ string: String) -> String {
            string.contains("late-child") ? updated.name(string) : pages.name(string)
        }
        func model(_ machine: PrismFindPage) -> String {
            machine.historyCount == updated.history ? updated.name(machine) : pages.name(machine)
        }
        func hit(_ range: NSRange) -> String {
            if range == NSRange(location: 0, length: 0) { return "-" }
            if change.page && range == NSRange(location: 0, length: 4) && page(view.string) == "P" {
                return "page"
            }
            for word in ["qold", "qmid", "qend", "qzfirst", "qzsecond", "qzthird"] {
                let span = (view.string as NSString).range(of: word)
                if span.location != NSNotFound && span.location == range.location {
                    return "\(word).\(range.length)"
                }
            }
            return "unknown"
        }
        func list<T>(_ values: [T]) -> String {
            values.isEmpty ? "-" : values.map { String(describing: $0) }.joined(separator: ",")
        }

        worker.studyPause = { number in
            if number == 1 || number == 2 {
                held.append(number)
                await (number == 1 ? first : second).enter(replies)
            }
        }
        worker.studyExit = { number, cancelled in
            #expect(!cancelled)
            retired.append(number)
        }
        worker.studyDecision = { number, retrying, decision in
            let value = decision.map { String(describing: $0) } ?? "nil"
            decisions.append("\(number)\(retrying ? "r" : ""):\(value)")
        }
        worker.studyIntent = { number, range in attempts.append("\(number):\(hit(range))") }
        worker.studyInstalled = { number, range, owner in
            #expect(owner === session)
            returned.append("\(number):\(hit(range))")
        }
        defer {
            worker.studyPause = nil
            worker.studyExit = nil
            worker.studyDecision = nil
            worker.studyIntent = nil
            worker.studyInstalled = nil
            first.finish()
            second.finish()
        }
        try field.typePrintableASCII("q")
        try await host.waitUntil("first worker", timeout: .seconds(8)) { replies.pendingIndices == [0] }
        try #require(worker.pending && held == [1] && retired.isEmpty)
        try #require(page(view.string) == "T" && pane.output == view.string)
        try watch.verify()
        let request = try attempt.map { current in try field.watchFocus { current(view) } }
        func enqueue() throws {
            try host.pressKey(.return)
            try host.pressKey(.return)
            try #require(worker.pending && worker.studyQueued == 2)
        }
        if change.retries {
            try enqueue()
            try #require(worker.studyNumber == 1)
        }

        func intervene() throws {
            try #require(!injected && worker.studyFinishing == 1 && !worker.pending && retired.isEmpty)
            injected = true
            events.append("x" + page(storage.string))
            try host.checkIsolation()
            if let pipe {
                let before = session.sampleForFind().1
                try pipe.emit(in: session)
                let after = session.sampleForFind()
                intake = after.1 &- before
                try #require(intake > 0 && after.0.export() == updated.transcript)
            }
            if change.page {
                // A later, independent presentation. Both operations run
                // outside processEditing, even for the post-write case.
                try #require(window.makeFirstResponder(view))
                try fixture.pageUp(in: pane)
                try #require(page(pane.output) == "P" && view.displayedRevision == session.liveRevision)
                let range = NSRange(location: 0, length: 4)
                view.setAccessibilitySelectedTextRange(range)
                try #require(view.selectedRange() == range && view.accessibilitySelectedTextRange() == range)
                try #require(view.selectedPlainText == String(pane.output.prefix(4)))
            } else if change == .paintSession || change == .paintReadSession {
                let other = try #require(fixture.left.terminal.fileSession)
                try #require(other !== session)
                view.fileSession = other
                watch.sample()
                view.fileSession = session
            } else if change.edits || change.repeatSearch {
                if change.edits { try field.typePrintableASCII("z") } else { try host.pressKey(.return) }
                try #require(worker.pending && worker.studyNumber == 2 && worker.studyQueued == 0)
                try enqueue()
                try #require(worker.studyNumber == 2)
            } else if !change.retries {
                try #require(window.makeFirstResponder(fixture.left.terminal))
                try #require(window.firstResponder === fixture.left.terminal)
                try #require(window.makeFirstResponder(client))
            }
            try host.checkIsolation()
        }

        func inject() {
            do { try intervene() } catch { Issue.record(error) }
        }
        // A controlled, synchronous reentry between forming an AX value
        // and returning it. No substitution, filtering or retry of the read.
        func read() -> String {
            var calls = 0
            var raw = ""
            defer { #expect(calls == 1) }
            func local() throws -> String {
                try watch.read {
                    view.studyRead = {
                        calls += 1
                        view.studyRead = nil
                        if change != .stable { inject() }
                    }
                    defer { view.studyRead = nil }
                    raw = pane.output
                    events.append("a" + page(raw))
                    return raw
                }
            }
            func accepted() throws -> String? {
                guard let request else { return try local() }
                let value = try request.read {
                    let answer = try local()
                    events.append("focused")
                    return answer
                }
                events.append("owned")
                guard session.sampleForFind().1 == initial.1 else {
                    events.append("mutated")
                    return nil
                }
                return value
            }
            do {
                if let answer = try accepted() {
                    #expect(answer == raw)
                    events.append("ok")
                }
            } catch let failure as AppKitTestError {
                events.append(failure.reason.rawValue)
            } catch {
                Issue.record(error)
            }
            // Always retain the original evidence for the TextKit observer.
            return raw
        }
        let previous = view.canCopy
        var refuseNext = false
        view.canCopy = {
            if refuseNext && worker.studyFinishing == 1 && view.mayPublishFind != nil {
                // A single denial is conclusive, even if a later check
                // would succeed. Never use a second answer to override it.
                refuseNext = false
                injected = true
                events.append("x" + page(storage.string))
                return false
            }
            if !injected && view.mayPublishFind != nil && worker.studyFinishing == 1
                && (change == .permissionFocus || change == .permissionEdit)
            {
                inject()
            }
            return previous()
        }
        view.studyPainted = {
            guard worker.studyFinishing == 1 && !injected else { return }
            if request != nil && [.stable, .paintSame, .paintIntake, .paintIntakeEdit].contains(change) {
                _ = read()
                return
            }
            switch change {
            case .paintFocus, .paintSession, .paintEdit, .paintSame, .paintIntake, .paintIntakeEdit,
                .paintPage:
                inject()
            case .paintRead, .paintReadSession, .paintReadEdit: _ = read()
            default: break
            }
        }
        view.studySelected = {
            guard worker.studyFinishing == 1 && !injected else { return }
            if change == .selectionFocus || change == .selectionEdit { inject() }
        }
        view.studyStorage = {
            guard worker.studyFinishing == 1 && !injected else { return }
            if change == .storageFocus || change == .storageEdit { inject() }
            if change == .storageIntake || change == .storageIntakeEdit { inject() }
            if change == .storageReadPage { _ = read() }
            if change == .storageDeny { refuseNext = true }
        }
        view.studyStored = {
            if worker.studyFinishing == 1 && !injected && (change == .storedPage || change == .storedEdit) {
                inject()
            }
        }
        defer {
            view.canCopy = previous
            view.studyPainted = nil
            view.studySelected = nil
            view.studyStorage = nil
            view.studyStored = nil
            view.studyRead = nil
        }

        defer { probe?.close() }
        try probe?.beforeObservers(view, storage: storage) { kind, text in events.append(kind + page(text)) }
        let center = NotificationCenter.default
        let edited: @MainActor @Sendable (Bool) -> Void = { will in
            guard storage.editedMask.contains(.editedCharacters) else { return }
            let text = storage.string
            let range = NSRange(location: 0, length: text.utf16.count)
            events.append((will ? "w" : "d") + page(text))
            let value: String
            if will, change == .willRead, !injected {
                value = read()
            } else {
                value = pane.output
            }
            #expect(view.textStorage === storage)
            #expect(view.string == text)
            #expect(value == text)
            #expect(view.accessibilityNumberOfCharacters() == range.length)
            #expect(view.accessibilityVisibleCharacterRange() == range)
            #expect(view.accessibilityString(for: range) == text)
            #expect(view.accessibilityAttributedString(for: range)?.string == text)
            let trigger = will ? change == .willFocus || change.duringWill : change == .didFocus
            if !injected && trigger { inject() }
        }
        let selected: @MainActor @Sendable () -> Void = {
            if view.selectedRange().length > 0 {
                notifications.append(hit(view.selectedRange()))
            }
        }
        let will = center.addObserver(
            forName: NSTextStorage.willProcessEditingNotification, object: storage, queue: nil
        ) {
            _ in MainActor.assumeIsolated { edited(true) }
        }
        let did = center.addObserver(
            forName: NSTextStorage.didProcessEditingNotification, object: storage, queue: nil
        ) {
            _ in MainActor.assumeIsolated { edited(false) }
        }
        let selection = center.addObserver(
            forName: NSTextView.didChangeSelectionNotification, object: view, queue: nil
        ) {
            _ in MainActor.assumeIsolated { selected() }
        }
        defer {
            center.removeObserver(will)
            center.removeObserver(did)
            center.removeObserver(selection)
        }

        func snapshot() throws -> String {
            try host.checkIsolation()
            try probe?.check()
            try #require(
                view.fileSession === session && view.window === window && view.textStorage === storage)
            try #require(view.displayedRevision == session.liveRevision && !view.restoringSelection)
            let live = session.sampleForFind()
            try #require(session.machine.export() == transcript && live.0.export() == transcript)
            try #require(view.string == pane.output && storage.string == pane.output)
            try #require(view.accessibilitySelectedTextRange() == view.selectedRange())
            try #require(
                try host.searchField("Find in Terminal").atLookup.value == (change.edits ? "qz" : "q"))
            if change.page {
                try #require(window.firstResponder === view)
                try #require(try pane.element.isFocused)
            } else {
                try #require(window.firstResponder === editor && editor.delegate === client)
                try #require(try field.isFocused)
            }
            if !change.emits {
                try #require(
                    fixture.left.terminal.selectedPlainText == nil
                        && fixture.left.output.contains("ready-tail"))
            }
            let location = page(storage.string) + model(live.0) + model(session.machine)
            let selected = hit(view.selectedRange())
            if selected == "page" {
                try #require(view.selectedPlainText == String(view.string.prefix(4)))
            } else {
                try #require(view.selectedPlainText == (selected == "-" ? nil : (change.edits ? "qz" : "q")))
            }
            return "\(location) \(selected) mutations=\(live.1 &- initial.1 &- intake)"
        }
        probe?.afterObservers()
        try replies.respond(to: 0, with: ())
        try await host.waitUntil("first retirement", timeout: .seconds(8)) { !retired.isEmpty }
        try #require(injected == (change != .stable) && retired == [1])
        if change.queued {
            try await host.waitUntil("replacement or retry", timeout: .seconds(8)) {
                replies.pendingIndices == [1]
            }
        }
        if change.emits {
            try await host.waitUntil("live output", timeout: .seconds(8)) {
                view.displayedRevision == session.liveRevision
                    && session.machine.historyCount == updated.history
            }
        }
        let context: String
        do {
            try watch.verify()
            context = "same"
        } catch let error as AppKitTestError {
            context = error.reason.rawValue
        }
        let middle = try snapshot()
        print(
            "ATL first \(name) \(context) \(middle) queued=\(worker.studyQueued) events=\(list(events))"
        )
        if change.queued {
            try #require(worker.pending && held == [1, 2])
            let current = try field.watchFocus { view.fileSession }
            try replies.respond(to: 1, with: ())
            try await host.waitUntil("all retirements", timeout: .seconds(8)) {
                retired.count >= 2 && !worker.pending
            }
            try current.verify()
        }
        try #require(!worker.pending && worker.studyQueued == 0 && worker.studyNumber == retired.count)
        try #require(replies.pendingIndices.isEmpty && replies.activeIndices.isEmpty)
        try #require(
            replies.deliveryOrder == (change.queued ? [0, 1] : [0])
                && replies.returnOrder == replies.deliveryOrder)
        let bars = view.subviews.compactMap { $0 as? TerminalFindControls }
        try #require(bars.count == 1)
        let label = try #require(bars.first?.studyFeedback)
        try #require(label.isHidden && label.stringValue.isEmpty)
        let final = try snapshot()
        let writes = "set=\(list(attempts)) returned=\(list(returned)) selection=\(list(notifications))"
        let jobs = "exit=\(list(retired)) decisions=\(list(decisions)) clears=\(worker.studyStarts)"
        print("ATL end \(name) \(final) \(jobs) \(writes) events=\(list(events))")
    }
}
