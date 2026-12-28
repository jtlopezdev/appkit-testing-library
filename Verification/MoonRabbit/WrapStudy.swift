// SPDX-FileCopyrightText: 2026 AppKitTesting contributors
// SPDX-License-Identifier: MPL-2.0

import AppKit
import AppKitTesting
import Testing

@testable import MoonRabbit

@MainActor
@Suite(.serialized)
struct WrapStudy {
    private enum Change: String, CaseIterable {
        case stable, storageEdit, willEdit, delegateEdit, didEdit
    }

    @Test func scenarios() async throws {
        for history in [true, false] {
            for change in Change.allCases { try await inspect(change, wrapHistory: history) }
        }
    }

    private func inspect(_ change: Change, wrapHistory: Bool) async throws {
        let wide = String(repeating: "W", count: 207)
        let fixture = try HostedTerminal(
            setup: """
                echo qold; echo qmid; echo qend
                \(wrapHistory ? "echo " + wide : "")
                /usr/bin/jot 3200
                \(wrapHistory ? "" : "echo " + wide)
                echo qzfirst; echo qzsecond; echo qzthird
                echo 'latest line ready-tail'
                """)
        defer { fixture.close() }
        try await fixture.waitForOutput("ready-tail")
        let host = fixture.host
        let pane = fixture.left
        let view = pane.terminal
        let session = try #require(view.fileSession)
        let pages = try Pages(rows: view.rows, columns: view.columns, wide: wide, wrapHistory: wrapHistory)
        let field = try fixture.openFind()
        let watch = try field.watchFocus { view.fileSession }
        let worker = try #require(view.liveFind?.worker)
        let storage = try #require(view.textStorage)
        let initial = session.sampleForFind()
        try #require(initial.0.export() == pages.transcript && initial.0.historyCount == pages.retained)
        let held = try ReplyQueue<Int, Void>(in: host)
        let first = ReplyResultGate()
        let second = ReplyResultGate()
        var retired: [Int] = []
        var decisions: [String] = []
        var writes: [Int] = []
        var events: [String] = []
        var edited = false

        worker.studyPause = { number in
            if number <= 2 { await (number == 1 ? first : second).enter(held) }
        }
        worker.studyExit = { number, cancelled in
            #expect(!cancelled)
            retired.append(number)
        }
        worker.studyDecision = { number, retry, decision in
            #expect(!retry)
            decisions.append("\(number):" + (decision.map { String(describing: $0) } ?? "nil"))
        }
        worker.studyInstalled = { number, _, owner in
            #expect(owner === session)
            writes.append(number)
        }
        defer {
            worker.studyPause = nil
            worker.studyExit = nil
            worker.studyDecision = nil
            worker.studyInstalled = nil
            first.finish()
            second.finish()
        }
        try field.typePrintableASCII("q")
        try await host.waitUntil("history proposal", timeout: .seconds(8)) { held.pendingIndices == [0] }
        let gate = FindWillCheck()
        try #require(storage.delegate == nil)
        if change == .delegateEdit {
            storage.delegate = gate
            view.studyApproval = gate
        }
        let sample: @MainActor @Sendable (String) -> Void = { phase in
            if phase == "w" || phase == "d" {
                guard storage.editedMask.contains(.editedCharacters) else { return }
            }
            let page = pages.check(pane)
            events.append(phase + page)
            guard !edited && worker.studyFinishing == 1 else { return }
            let duringWill = change == .willEdit || change == .delegateEdit
            if (phase == "b" && change == .storageEdit) || (phase == "w" && duringWill)
                || (phase == "d" && change == .didEdit)
            {
                edited = true
                do {
                    try field.typePrintableASCII("z")
                    try #require(worker.pending && worker.studyNumber == 2)
                    try host.pressKey(.return)
                    try host.pressKey(.return)
                    try #require(worker.studyQueued == 2)
                } catch {
                    Issue.record(error)
                }
            }
        }
        view.studyPainted = { sample("p") }
        view.studySelected = { sample("s") }
        view.studyStorage = { sample("b") }
        view.studyStored = { sample("e") }
        gate.observe = { _ in sample("g") }
        let center = NotificationCenter.default
        let will = center.addObserver(
            forName: NSTextStorage.willProcessEditingNotification, object: storage, queue: nil
        ) { _ in
            MainActor.assumeIsolated { sample("w") }
        }
        let did = center.addObserver(
            forName: NSTextStorage.didProcessEditingNotification, object: storage, queue: nil
        ) { _ in
            MainActor.assumeIsolated { sample("d") }
        }
        defer {
            center.removeObserver(will)
            center.removeObserver(did)
            view.studyPainted = nil
            view.studySelected = nil
            view.studyStorage = nil
            view.studyStored = nil
            view.studyApproval = nil
            gate.observe = nil
            if storage.delegate === gate { storage.delegate = nil }
        }
        let name = (wrapHistory ? "history " : "tail ") + change.rawValue
        func snapshot(_ phase: String, word: String?) throws {
            try host.checkIsolation()
            try watch.verify()
            try #require(view.fileSession === session && view.textStorage === storage)
            try #require(view.displayedRevision == session.liveRevision && !view.restoringSelection)
            try #require(gate.action == nil)
            let query = change == .stable ? "q" : "qz"
            try #require(try host.searchField("Find in Terminal").atLookup.value == query)
            let live = session.sampleForFind()
            let page = change == .stable ? pages.history : pages.tail
            let offset = change == .stable ? pages.retained - 1 : 0
            for machine in [session.machine, live.0] {
                try #require(machine.export() == pages.transcript && machine.scrolledBack == offset)
                let lines = machine.viewport().map { row in
                    row.map(\.text).joined().trimmingCharacters(in: .whitespaces)
                }
                try #require(lines == page.rows && machine.viewportJoins == page.joins)
            }
            let id = pages.check(pane)
            try #require(id == (change == .stable ? "H" : "T"))
            if let word {
                let native = (page.physical as NSString).range(of: word)
                let logical = (page.logical as NSString).range(of: word)
                try #require(native.location != NSNotFound && logical.location != NSNotFound)
                try #require(
                    view.selectedRange() == NSRange(location: native.location, length: query.utf16.count))
                let target = NSRange(location: logical.location, length: query.utf16.count)
                try #require(view.accessibilitySelectedTextRange() == target)
                try #require(view.accessibilitySelectedText() == query && view.selectedPlainText == query)
            } else {
                try #require(view.selectedRange() == NSRange(location: 0, length: 0))
                try #require(view.selectedPlainText == nil)
            }
            let jobs = "exit=\(retired) decisions=\(decisions.joined(separator: ",")) set=\(writes)"
            let state = "mutations=\(live.1 &- initial.1) queued=\(worker.studyQueued)"
            print(
                "ATL \(phase) \(name) \(id) \(word ?? "-") \(state) \(jobs) events=\(events.joined(separator: ","))"
            )
        }

        try held.respond(to: 0, with: ())
        try await host.waitUntil("retired history", timeout: .seconds(8)) { !retired.isEmpty }
        try #require(edited == (change != .stable) && retired == [1])
        if edited {
            try await host.waitUntil("held replacement", timeout: .seconds(8)) { held.pendingIndices == [1] }
        }
        try snapshot("first", word: edited ? nil : "qold")
        if edited {
            try held.respond(to: 1, with: ())
            try await host.waitUntil("new results", timeout: .seconds(8)) {
                retired.count == 4 && !worker.pending
            }
        }
        try #require(!worker.pending && held.pendingIndices.isEmpty && held.activeIndices.isEmpty)
        try #require(held.deliveryOrder == (edited ? [0, 1] : [0]) && held.returnOrder == held.deliveryOrder)
        try snapshot("end", word: edited ? "qzthird" : "qold")
    }
}

// An independent ASCII grid. Only W runs can wrap. No rendering, search
// or accessibility method supplies expected characters or line boundaries.
private struct Page {
    let rows: [String]
    let joins: [Bool]
    var physical: String { rows.joined(separator: "\n") }
    var logical: String {
        var value = ""
        for i in rows.indices {
            if i > 0 && !joins[i] { value += "\n" }
            value += rows[i]
        }
        return value
    }
}

private struct Pages {
    let history: Page
    let tail: Page
    let transcript: String
    let retained: Int

    init(rows: Int, columns: Int, wide: String, wrapHistory: Bool) throws {
        var lines = ["latest line", "qold", "qmid", "qend"]
        if wrapHistory { lines.append(wide) }
        lines.append(contentsOf: (1...3200).map(String.init))
        if !wrapHistory { lines.append(wide) }
        lines += ["qzfirst", "qzsecond", "qzthird", "latest line ready-tail", ""]
        transcript = lines.joined(separator: "\n") + "\n"
        try #require(columns >= 22 && columns < wide.count)
        var grid: [String] = []
        var joins: [Bool] = []
        for line in lines {
            grid.append(String(line.prefix(columns)))
            joins.append(false)
            for start in stride(from: columns, to: line.count, by: columns) {
                grid.append(String(line.dropFirst(start).prefix(columns)))
                joins.append(true)
            }
        }
        try #require(rows > 8 + wide.count / columns && rows < 500)
        retained = grid.count - rows
        history = Page(rows: Array(grid[1...rows]), joins: Array(joins[1...rows]))
        tail = Page(rows: Array(grid.suffix(rows)), joins: Array(joins.suffix(rows)))
        try #require(history.joins != tail.joins)
    }

    @MainActor func check(_ pane: HostedPane) -> String {
        let view = pane.terminal
        let text = view.string
        let output = pane.output
        let inHistory = text == history.physical
        let page = inHistory ? history : tail
        let other = inHistory ? tail : history
        let mixed = output != page.logical
        let expected = mixed ? Page(rows: page.rows, joins: other.joins) : page
        #expect(text == page.physical && view.textStorage?.string == text)
        #expect(output == expected.logical && view.joins == expected.joins)
        let range = NSRange(location: 0, length: expected.logical.utf16.count)
        #expect(view.accessibilityNumberOfCharacters() == range.length)
        #expect(view.accessibilityVisibleCharacterRange() == range)
        #expect(view.accessibilityString(for: range) == expected.logical)
        #expect(view.accessibilityAttributedString(for: range)?.string == expected.logical)
        let lines = expected.logical.components(separatedBy: "\n")
        var start = 0
        for (i, line) in lines.enumerated() {
            let length = line.utf16.count + (i + 1 < lines.count ? 1 : 0)
            #expect(view.accessibilityLine(for: start) == i)
            #expect(view.accessibilityRange(forLine: i) == NSRange(location: start, length: length))
            start += length
        }
        if inHistory { return mixed ? "R" : "H" }
        return mixed ? "M" : "T"
    }
}
