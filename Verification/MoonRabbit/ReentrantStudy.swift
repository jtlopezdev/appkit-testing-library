// SPDX-FileCopyrightText: 2026 AppKitTesting contributors
// SPDX-License-Identifier: MPL-2.0

import AppKit
import AppKitTesting
import Darwin
import Testing

@testable import MoonRabbit

@MainActor
@Suite(.serialized)
struct ReentrantStudy {
    private enum Change: String, CaseIterable {
        case stable, focus, session, move, anchored, replace
        case permission, permissionSame, edit, same, rebindEdit, selection
        case intake, intakeEdit
        var emits: Bool { self == .intake || self == .intakeEdit }
        var nested: Bool { ![.stable, .focus, .session, .move, .anchored, .replace, .intake].contains(self) }
        var preflight: Bool { self == .permission || self == .permissionSame }
        var unchanged: Bool { self == .same || self == .permissionSame }
    }

    @Test func scenarios() async throws {
        for change in Change.allCases { try await search(change) }
    }

    private func search(_ change: Change) async throws {
        let pipe = change.emits ? try OutputStep() : nil
        defer { pipe?.close() }
        let fixture = try HostedTerminal(historyThen: pipe?.command ?? "")
        defer { fixture.close() }
        try await fixture.waitForOutput("ready-tail")
        let pane = change.emits ? fixture.left : try await fixture.split()
        let host = fixture.host
        try await host.waitUntil("tail", timeout: .seconds(8)) { pane.output.contains("ready-tail") }
        let view = pane.terminal
        let session = try #require(view.fileSession)
        let window = try #require(fixture.window as? TerminalWindow)
        if change == .anchored { try fixture.pageUp(in: pane) }
        let field = try fixture.openFind()
        let editor = try #require(window.firstResponder as? NSTextView)
        let client = try #require(editor.delegate as? NSTextField)
        let worker = try #require(view.liveFind?.worker)
        let replacement = PrismSession(frame: view.frame)
        let untouched = replacement.sampleForFind()
        let otherText = replacement.terminal.string
        let otherRevision = replacement.liveRevision
        defer {
            view.fileSession = session
            replacement.close()
        }
        func checkOwner() throws {
            try #require(view.fileSession === (change == .replace ? replacement : session))
            try #require(session.terminal === view && view.window === window && replacement.terminal !== view)
            try #require(
                replacement.terminal.string == otherText && replacement.liveRevision == otherRevision)
            let other = replacement.sampleForFind()
            try #require(other.1 == untouched.1 && other.0.export() == untouched.0.export())
            if change == .move {
                try #require(window.firstResponder === fixture.left.terminal)
                try #require(try fixture.left.element.isFocused)
            } else {
                try #require(window.firstResponder === editor && editor.delegate === client)
                try #require(try field.isFocused)
            }
        }
        let watch = try field.watchFocus { view.fileSession }
        let prior = window.onFirstResponderChanged
        window.onFirstResponderChanged = { [weak watch] responder in
            watch?.sample()
            prior?(responder)
        }
        defer { window.onFirstResponderChanged = prior }

        let releases = try ReplyQueue<Int, Void>(in: host)
        let first = ReplyResultGate()
        let second = ReplyResultGate()
        var held: [Int] = []
        var retired: [String] = []
        var decisions: [String] = []
        var setters: [String] = []
        var returned: [String] = []
        var selection: [String] = []
        var pages: [String] = []
        let storage = try #require(view.textStorage)
        let pagesByText = try ExpectedPages(rows: view.rows)
        let updated = try ExpectedPages(rows: view.rows, appended: true)
        let transcript = change.emits ? updated.transcript : pagesByText.transcript
        var received: UInt64 = 0
        let original = session.sampleForFind()
        let start = change == .anchored ? "P" : "T"
        try #require(original.0.scrolledBack == (change == .anchored ? view.rows : 0))
        try #require(original.0.historyCount == pagesByText.history)
        try #require(original.0.export() == pagesByText.transcript)
        func machinePage(_ machine: PrismFindPage) -> String {
            machine.historyCount == updated.history ? updated.name(machine) : pagesByText.name(machine)
        }
        func model() -> String {
            machinePage(session.sampleForFind().0) + machinePage(session.machine)
        }
        func textPage() -> String {
            view.string.contains("late-child") ? updated.name(view.string) : pagesByText.name(view.string)
        }
        func marker(_ range: NSRange) -> String {
            if range == NSRange(location: 0, length: 0) { return "-" }
            for word in ["qold", "qmid", "qend", "qzfirst", "qzsecond", "qzthird"] {
                let location = (view.string as NSString).range(of: word).location
                if location != NSNotFound && range.location == location {
                    return "\(word).\(range.length)"
                }
            }
            return "unknown"
        }
        worker.studyPause = { number in
            if number == 1 || (number == 2 && (change.nested || change.emits)) {
                held.append(number)
                await (number == 1 ? first : second).enter(releases)
            }
        }
        worker.studyExit = { number, cancelled in retired.append("\(number)\(cancelled ? "x" : "")") }
        worker.studyDecision = { number, retrying, result in
            let value = result.map { String(describing: $0) } ?? "nil"
            decisions.append("\(number)\(retrying ? "r" : ""):\(value)")
        }
        worker.studyIntent = { number, range in setters.append("\(number):\(marker(range))") }
        worker.studyInstalled = { number, range, owner in
            #expect(owner === session)
            returned.append("\(number):\(marker(range))")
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
        try await host.waitUntil("computed result", timeout: .seconds(8)) { releases.pendingIndices == [0] }
        try #require(worker.pending && worker.studyNumber == 1 && retired.isEmpty && held == [1])
        try #require(model() == start + start && textPage() == start)
        try watch.verify()
        if change == .intake {
            try host.pressKey(.return)
            try host.pressKey(.return)
            try #require(worker.studyQueued == 2 && worker.studyNumber == 1)
        }

        var interventions = 0
        func intervene() throws {
            try #require(worker.studyFinishing == 1 && !worker.pending && retired.isEmpty)
            interventions += 1
            if let pipe {
                let before = session.sampleForFind().1
                try pipe.emit(in: session)
                let after = session.sampleForFind()
                received = after.1 &- before
                try #require(received > 0 && after.0.export() == updated.transcript)
            }
            if change == .session || change == .rebindEdit || change == .replace {
                view.fileSession = replacement
                watch.sample()
                if change != .replace { view.fileSession = session }
            }
            switch change {
            case .stable, .session, .replace, .intake: break
            case .focus, .anchored, .move:
                try #require(window.makeFirstResponder(fixture.left.terminal))
                try #require(window.firstResponder === fixture.left.terminal)
                if change != .move { try #require(window.makeFirstResponder(client)) }
            case .permission, .permissionSame, .edit, .same, .rebindEdit, .selection, .intakeEdit:
                let newer = try field.watchFocus { view.fileSession }
                if change.unchanged {
                    try host.pressKey(.return)
                } else {
                    try field.typePrintableASCII("z")
                }
                try #require(worker.pending && worker.studyNumber == 2 && worker.studyQueued == 0)
                try host.pressKey(.return)
                try host.pressKey(.return)
                try #require(worker.studyQueued == 2 && worker.studyNumber == 2)
                try newer.verify()
            }
        }
        let previous = view.canCopy
        view.canCopy = {
            if change.preflight && interventions == 0 && worker.studyFinishing == 1 {
                do { try intervene() } catch { Issue.record(error) }
            }
            return previous()
        }
        defer { view.canCopy = previous }
        let center = NotificationCenter.default
        let edited: @MainActor @Sendable () -> Void = {
            guard storage.editedMask.contains(.editedCharacters) else { return }
            let page = textPage()
            pages.append("\(page)/\(model())")
            if !change.preflight && change != .selection && interventions == 0 && page == "H" {
                #expect(view.restoringSelection && view.displayedRevision == nil)
                do { try intervene() } catch { Issue.record(error) }
            }
        }
        let selected: @MainActor @Sendable () -> Void = {
            guard !view.restoringSelection && view.selectedRange().length > 0 else { return }
            selection.append(marker(view.selectedRange()))
            if change == .selection && interventions == 0 {
                do { try intervene() } catch { Issue.record(error) }
            }
        }
        let token = center.addObserver(
            forName: NSTextStorage.didProcessEditingNotification, object: storage, queue: nil
        ) { _ in MainActor.assumeIsolated { edited() } }
        let selectedToken = center.addObserver(
            forName: NSTextView.didChangeSelectionNotification, object: view, queue: nil
        ) { _ in MainActor.assumeIsolated { selected() } }
        defer {
            center.removeObserver(token)
            center.removeObserver(selectedToken)
        }

        try releases.respond(to: 0, with: ())
        try await host.waitUntil("outer completion", timeout: .seconds(8)) { !retired.isEmpty }
        try #require(interventions == 1 && retired == ["1"])
        try #require(
            releases.deliveryOrder == [0] && releases.returnOrder == [0] && releases.activeIndices.isEmpty)
        let awaitsSecond = change.nested || (change == .intake && worker.pending)
        if awaitsSecond {
            try await host.waitUntil("nested computation", timeout: .seconds(8)) {
                releases.pendingIndices == [1]
            }
        }
        try checkOwner()
        if !change.emits { try #require(fixture.left.terminal.fileSession?.isScrolledBack == false) }
        let state: String
        do {
            try watch.verify()
            state = "same"
        } catch let failure as AppKitTestError {
            state = failure.reason.rawValue
        }
        let prefix = "ATL nested \(change.rawValue) \(state)"
        if change.emits {
            try await host.waitUntil("output frame", timeout: .seconds(8)) {
                view.displayedRevision == session.liveRevision
                    && session.machine.historyCount == updated.history
            }
        }
        try #require(view.displayedRevision == session.liveRevision && pane.output == view.string)
        try #require(
            session.machine.export() == transcript && session.sampleForFind().0.export() == transcript)
        let middle = "\(textPage())\(model()) pending=\(worker.pending) queued=\(worker.studyQueued)"
        let mutation = session.sampleForFind().1 &- original.1 &- received
        func list(_ rows: [String]) -> String { rows.isEmpty ? "-" : rows.joined(separator: ",") }
        print("\(prefix) \(middle) mutations=\(mutation) selected=\(marker(view.selectedRange()))")
        if awaitsSecond {
            try #require(held == [1, 2])
            let current = try field.watchFocus { view.fileSession }
            try releases.respond(to: 1, with: ())
            try await host.waitUntil("newer work retired", timeout: .seconds(8)) {
                retired.count >= 2 && !worker.pending
            }
            try #require(releases.deliveryOrder == [0, 1] && releases.returnOrder == [0, 1])
            try current.verify()
        }
        try #require(!worker.pending && worker.studyQueued == 0 && releases.pendingIndices.isEmpty)
        try #require(worker.studyNumber == retired.count && releases.activeIndices.isEmpty)
        try checkOwner()
        let query = change.nested && !change.unchanged ? "qz" : "q"
        try #require(try host.searchField("Find in Terminal").atLookup.value == query)
        try #require(view.selectedPlainText == (view.selectedRange().length == 0 ? nil : query))
        let bars = view.subviews.compactMap { $0 as? TerminalFindControls }
        try #require(bars.count == 1)
        let label = try #require(bars.first?.studyFeedback)
        try #require(label.isHidden && label.stringValue.isEmpty)
        if !change.emits { try #require(fixture.left.terminal.selectedPlainText == nil) }
        try #require(
            session.machine.export() == transcript && session.sampleForFind().0.export() == transcript)
        try #require(view.displayedRevision == session.liveRevision && pane.output == view.string)
        try host.checkIsolation()
        let final = "\(textPage())\(model()) selected=\(marker(view.selectedRange()))"
        let records = "exit=\(list(retired)) decisions=\(list(decisions)) starts=\(worker.studyStarts)"
        let actions = "set=\(list(setters)) returned=\(list(returned)) selection=\(list(selection))"
        print("ATL done \(change.rawValue) \(final) \(records) \(actions) pages=\(list(pages))")
    }
}

extension HostedTerminal {
    init(historyThen command: String) throws {
        try self.init(
            setup: """
                echo qold; echo qmid; echo qend
                /usr/bin/jot 3200
                echo qzfirst; echo qzsecond; echo qzthird
                echo 'latest line ready-tail'
                \(command)
                """)
    }

    func pageUp(in pane: HostedPane) throws {
        let view = pane.terminal
        let session = try #require(view.fileSession)
        // A real non-tail starting page rules out "always return to bottom".
        // Dispatch once inside this hidden window. Never post to an event queue.
        try host.checkIsolation()
        try #require(view.window === window && window.firstResponder === view)
        try #require(try pane.element.isFocused)
        let key = String(NSEvent.SpecialKey.pageUp.unicodeScalar)
        let event = try #require(
            NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: [.shift, .function],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                context: nil, characters: key, charactersIgnoringModifiers: key, isARepeat: false,
                keyCode: 116))
        try #require(event.window === window)
        window.sendEvent(event)
        try host.checkIsolation()
        try #require(window.firstResponder === view && view.fileSession === session)
        try #require(session.machine.scrolledBack == view.rows)
    }
}

// Derive complete pages from the child script and the actual grid height.
// Compare the live and presented machines independently of the text view.
struct ExpectedPages {
    let history: Int
    let transcript: String
    private let names: [Int: String]
    private let contents: [String: String]

    init(rows: Int, appended: Bool = false) throws {
        var lines = ["latest line", "qold", "qmid", "qend"]
        lines.append(contentsOf: (1...3200).map(String.init))
        lines.append(contentsOf: ["qzfirst", "qzsecond", "qzthird", "latest line ready-tail"])
        if appended { lines.append("late-child") }
        lines.append("")
        transcript = lines.joined(separator: "\n") + "\n"
        try #require((7...500).contains(rows))
        history = lines.count - rows
        let extra = appended ? 1 : 0
        names = [
            0: appended ? "U" : "T", rows: "P", history - 1: "H", 4 + extra: "A", 3 + extra: "B",
            2 + extra: "C",
        ]
        var expected: [String: String] = [:]
        for (offset, name) in names {
            let start = history - offset
            expected[lines[start..<(start + rows)].joined(separator: "\n")] = name
        }
        try #require(expected.count == names.count)
        contents = expected
    }

    func name(_ text: String) -> String { contents[text] ?? "unknown" }

    func name(_ machine: PrismFindPage) -> String {
        let rendered = machine.viewport().map { row in
            row.map(\.text).joined().trimmingCharacters(in: .whitespaces)
        }.joined(separator: "\n")
        guard machine.historyCount == history, let page = names[machine.scrolledBack],
            name(rendered) == page
        else { return "unknown" }
        return page
    }
}

// Only the PTY reader may signal this gate. It never needs the main actor.
// A timeout is a failed experiment, never permission to infer delivery.
final class OutputStep {
    private let directory: URL
    private let pipe: FileHandle
    let command: String

    init() throws {
        let files = FileManager.default
        let folder = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try files.createDirectory(
            at: folder, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        do {
            let path = folder.appendingPathComponent("step").path
            try #require(!path.contains("'") && mkfifo(path, 0o600) == 0)
            let fd = open(path, O_RDWR | O_NONBLOCK | O_CLOEXEC)
            try #require(fd >= 0)
            directory = folder
            pipe = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
            command = "IFS= read -r step < '\(path)' && echo late-child"
        } catch {
            try? files.removeItem(at: folder)
            throw error
        }
    }

    func emit(in session: PrismSession) throws {
        let done = DispatchSemaphore(value: 0)
        session.studyIntake.withLock { $0 = done }
        defer { session.studyIntake.withLock { $0 = nil } }
        try pipe.write(contentsOf: Data("go\n".utf8))
        try #require(done.wait(timeout: .now() + 3) == .success)
    }

    func close() {
        try? pipe.close()
        try? FileManager.default.removeItem(at: directory)
    }
}
