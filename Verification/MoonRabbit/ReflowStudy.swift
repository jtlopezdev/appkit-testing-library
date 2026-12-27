// SPDX-FileCopyrightText: 2026 AppKitTesting contributors
// SPDX-License-Identifier: MPL-2.0

import AppKit
import AppKitTesting
import Testing

@testable import MoonRabbit

// Build both representations from the child script. Neither an AX answer
// nor the consumer's wrap translator supplies an expected offset.
private struct Screen {
    let physical: String
    let logical: String
    let rows: [String]
    let joins: [Bool]
    let wrapped: Bool
    let a: Int
    let b: Int
    let second: Int

    init(
        width: Int, height: Int, wrapped: Bool, output: String? = nil, replaced: Bool = false,
        shifted: Bool = false
    ) {
        self.wrapped = wrapped
        let edge = String(repeating: "0", count: width - 2) + "AB"
        let right = replaced ? String(edge.dropLast()) + "Z" : edge
        let tail = "🦊e\u{301}界XY"
        let head = "latest line"
        let between = shifted ? "middleXYZ" : "middle"
        let end = ["ready-tail"] + (output.map { [$0] } ?? [])
        let body =
            wrapped ? [head, edge, tail, between, right, tail] : [head, edge + tail, between, right + tail]
        let blank = Array(repeating: "", count: height - body.count - end.count)
        rows = body + end + blank
        joins = rows.indices.map { wrapped && ($0 == 2 || $0 == 5) }
        physical = rows.joined(separator: "\n")
        logical = ([head, edge + tail, between, right + tail] + end + blank).joined(separator: "\n")
        a = head.utf16.count + 1 + width - 2
        second = a + width + tail.utf16.count + between.utf16.count + 2
        b = second + (wrapped ? 1 : 0)
    }

    @MainActor
    func check(_ pane: HostedPane) throws {
        let view = pane.terminal
        let session = try #require(view.fileSession)
        try #require(view.displayedRevision == session.liveRevision && !view.restoringSelection)
        try #require(
            view.string.utf16.elementsEqual(physical.utf16) && pane.output.utf16.elementsEqual(logical.utf16))
        try #require(view.joins == joins && view.rows == rows.count)
        let full = NSRange(location: 0, length: logical.utf16.count)
        try #require(view.accessibilityVisibleCharacterRange() == full)
        try #require(
            view.accessibilityAttributedString(for: full)?.string.utf16.elementsEqual(logical.utf16) == true)
        for machine in [session.machine, session.sampleForFind().0] {
            try #require(machine.viewportJoins == joins && machine.columns == view.columns)
            try #require(machine.export().utf16.elementsEqual((logical + "\n").utf16))
            let text = machine.viewport().map { $0.map(\.text).joined().trimmingCharacters(in: .whitespaces) }
            try #require(text.map { Array($0.utf16) } == rows.map { Array($0.utf16) })
        }
    }
}

extension Screen {
    func selection(_ key: String) -> NSRange {
        let extra = wrapped ? 1 : 0
        switch key {
        case "A": return NSRange(location: a, length: 7 + extra)
        case "B": return NSRange(location: b, length: 7 + extra)
        case "P": return NSRange(location: b + 2, length: 0)
        case "F": return NSRange(location: b + 2 + extra, length: 0)
        case "J": return NSRange(location: b + 2 + extra, length: 2)
        case "D": return NSRange(location: b + 4 + extra, length: 2)
        case "S": return NSRange(location: b + 2, length: 1)
        case "E": return NSRange(location: physical.utf16.count, length: 0)
        default: return NSRange(location: 0, length: 0)
        }
    }

    @MainActor
    func observe(_ view: PrismTerminalView, previous: Screen? = nil) -> String {
        let r = view.selectedRange()
        let x = view.accessibilitySelectedTextRange()
        let native = view.selectedRanges.map(\.rangeValue)
        let ax = view.accessibilitySelectedTextRanges()?.map(\.rangeValue)
        let side = view.selectionAffinity == .upstream ? "u" : "d"
        guard
            native.allSatisfy({ range in
                range.location >= 0 && range.length >= 0 && range.location <= physical.utf16.count
                    && range.length <= physical.utf16.count - range.location
            })
        else {
            return "out"
        }
        func translate(_ offset: Int) -> Int {
            guard wrapped else { return offset }
            return offset - [a + 2, b + 2].filter { $0 < offset }.count
        }
        let translated = native.map { range in
            NSRange(
                location: translate(range.location),
                length: translate(NSMaxRange(range)) - translate(range.location))
        }
        guard native.first == r, translated == ax, translated.first == x else { return "offset" }
        let text = translated.filter { $0.length > 0 }.map { (logical as NSString).substring(with: $0) }
            .joined(separator: "\n")
        let units = r.length == 0 ? nil : Array(text.utf16)
        guard view.selectedPlainText.map({ Array($0.utf16) }) == units,
            view.accessibilitySelectedText().map({ Array($0.utf16) }) == units
        else { return "text" }
        if native == [selection("A"), selection("B")] { return "M" + side }
        if let previous, native == [previous.selection("A"), previous.selection("B")] { return "!M" + side }
        guard native.count == 1 else { return "plural" }
        for name in ["A", "B", "J", "D", "0", "E", "P", "F", "S"] where selection(name) == r {
            return name + side
        }
        if let previous {
            for name in ["A", "B", "P", "F", "S"] where previous.selection(name) == r {
                return "!" + name + side
            }
        }
        return "\(r.location)+\(r.length)\(side)/\(x.location)+\(x.length)"
    }
}

@MainActor
@Suite(.serialized)
struct ReflowStudy {
    @Test func scenarios() async throws {
        for mode in ReflowMode.allCases {
            ReflowMode.current = mode
            defer { ReflowMode.current = .guarded }
            for change in Change.allCases { try await run(change, mode: mode) }
        }
    }

    private enum Change: String, CaseIterable {
        case widen, narrow, upstream, downstream, round, reverse, separator, multiple
        case storage, will, did, stored, nested, reassert, flip, track, atEnd, ax, plural
        case output, other, changed, identical, liveWill, liveDid, liveStored, race, raceChanged
        case key, shift, quiet, edge, rechoose, preserved, overwritten, notification
        var live: Bool {
            [
                .output, .other, .changed, .identical, .liveWill, .liveDid, .liveStored, .key, .shift, .quiet,
                .preserved, .overwritten,
            ].contains(self)
        }
        var race: Bool { self == .race || self == .raceChanged }
        var startsWide: Bool { [.narrow, .upstream, .downstream].contains(self) }
        var roundTrip: Bool { [.round, .reverse, .edge, .rechoose].contains(self) }
        var phase: String? {
            switch self {
            case .preserved, .overwritten, .storage, .race, .raceChanged: "s"
            case .will, .liveWill, .nested, .atEnd, .plural: "w"
            case .did, .liveDid, .reassert, .flip, .track, .ax: "d"
            case .stored, .liveStored: "t"
            case .notification: "n"
            default: nil
            }
        }
    }

    private func run(_ change: Change, mode: ReflowMode) async throws {
        let gate = try OutputStep()
        defer { gate.close() }
        let output: String
        switch change {
        case .shift: output = "printf '\\033[4;7HXYZ\\033[8;1Hlate-child\\n'"
        case .quiet: output = "printf '\\033[5;%sHB\\033[7;1H\\n' \"$2\""
        case .changed, .preserved, .overwritten:
            output = "printf '\\033[5;%sHZ\\033[8;1Hlate-child\\n' \"$2\""
        case .identical: output = "printf '\\033[5;%sHB\\033[8;1Hlate-child\\n' \"$2\""
        case .other: output = "printf '\\033[2;%sHB\\033[8;1Hlate-child\\n' \"$2\""
        case .raceChanged: output = "printf '\\033[4;%sHZ\\033[6;1Hlate-child\\n' \"$2\""
        default: output = "echo late-child"
        }
        let script =
            change == .key
            ? """
            IFS= read -r seq
            printf 'key-%s\\n' "$(printf '%s' "$seq" | /usr/bin/od -An -tx1 | /usr/bin/tr -d ' ')"
            """ : gate.command.replacingOccurrences(of: "echo late-child", with: output)
        let fixture = try HostedTerminal(
            setup: """
                set -- $(/bin/stty size)
                printf '%0*dAB🦊e\u{301}界XY\\n' "$(($2 - 2))" 0
                echo middle
                printf '%0*dAB🦊e\u{301}界XY\\n' "$(($2 - 2))" 0
                echo ready-tail
                \(script)
                """)
        defer { fixture.close() }
        let host = fixture.host
        let pane = fixture.left
        let view = pane.terminal
        let session = try #require(view.fileSession)
        let ink = try #require(view.textStorage)
        func settle(_ line: String) async throws {
            try await host.waitUntil("complete child line", timeout: .seconds(8)) {
                pane.output.contains(line + "\n") && !session.studyReceiving.withLock { $0 }
                    && !session.output.studyDrawing
            }
        }
        try await settle("ready-tail")
        let watch = try pane.element.watchFocus { view.fileSession }
        let small = try host.contentSize
        let width = view.columns
        let height = view.rows
        try #require(width >= 40 && height >= 12 && !view.isEditable)
        let large = NSSize(width: small.width + 170, height: small.height)
        let narrow = Screen(width: width, height: height, wrapped: true)
        let wide = Screen(width: width, height: height, wrapped: false)
        let initial = change.startsWide ? wide : narrow
        let result = change == .key ? "key-1b5b313b3243" : "late-child"
        let final = Screen(
            width: width, height: height, wrapped: change.live || change.startsWide || change.roundTrip,
            output: (change.live && change != .quiet) || change.race ? result : nil,
            replaced: [.changed, .preserved, .overwritten, .raceChanged].contains(change),
            shifted: change == .shift)
        try narrow.check(pane)
        if change.startsWide {
            try host.resize(to: large)
            try #require(view.columns > width + 9)
        }
        try initial.check(pane)
        let seed: String
        switch change {
        case .round, .edge, .rechoose, .upstream, .downstream: seed = "P"
        case .reverse: seed = "F"
        case .separator: seed = "S"
        default:
            seed =
                change.phase == nil || change == .flip || change == .reassert || change == .preserved
                ? "B" : "A"
        }
        if change == .multiple {
            view.setSelectedRanges(
                ["A", "B"].map { NSValue(range: initial.selection($0)) }, affinity: .upstream,
                stillSelecting: false)
        } else {
            let down = [.downstream, .reverse, .edge, .rechoose].contains(change)
            view.setSelectedRange(
                initial.selection(seed), affinity: down ? .downstream : .upstream, stillSelecting: false)
        }
        let start = initial.observe(view)
        let prior = session.machine
        let revision = session.liveRevision
        var trace = [start]
        var injected = false
        var edits = 0
        var beforeWrite = false
        var nested = false
        let event: @MainActor @Sendable (String) -> Void = { phase in
            // Choose the expected page by the schedule. Reading the view
            // to choose it would allow the old page to pass at "did".
            if phase == "s" { edits += 1 }
            let previous = edits > 1 ? wide : initial
            let next = edits == 1 && (change.roundTrip || change.race) ? wide : final
            let page = beforeWrite ? previous : next
            if phase == "w" || phase == "d" {
                #expect(ink.editedMask.contains(.editedCharacters))
            }
            #expect(view.string.utf16.elementsEqual(page.physical.utf16))
            #expect(pane.output.utf16.elementsEqual(page.logical.utf16))
            #expect(view.joins == page.joins && view.textStorage === ink)
            #expect(view.displayedRevision == nil)
            let now = page.observe(view, previous: previous)
            trace.append(phase + now)
            if change == .nested && phase == "n" && now == "Bu" && injected && !nested {
                nested = true
                view.setSelectedRange(page.selection("J"), affinity: .downstream, stillSelecting: false)
            }
            guard !injected && phase == change.phase else { return }
            injected = true
            switch change {
            case .preserved:
                view.setSelectedRange(page.selection("A"), affinity: .downstream, stillSelecting: false)
            case .ax:
                view.setAccessibilitySelectedTextRange(NSRange(location: page.second, length: 7))
            case .plural:
                view.setAccessibilitySelectedTextRanges(
                    [page.a, page.second].map { NSValue(range: NSRange(location: $0, length: 7)) })
            case .flip, .track:
                view.setSelectedRange(
                    page.selection("B"), affinity: .downstream, stillSelecting: change == .track)
            case .atEnd:
                view.setSelectedRange(page.selection("E"), affinity: .upstream, stillSelecting: false)
            default:
                view.setSelectedRange(page.selection("B"), affinity: .upstream, stillSelecting: false)
            }
            trace.append("x" + page.observe(view))
            if change.race {
                do { try gate.emit(in: session) } catch { Issue.record(error) }
            }
        }
        view.studyStorage = {
            beforeWrite = true
            defer { beforeWrite = false }
            event("s")
        }
        view.studyStored = { event("t") }
        let center = NotificationCenter.default
        let will = center.addObserver(
            forName: NSTextStorage.willProcessEditingNotification, object: ink, queue: nil
        ) {
            _ in MainActor.assumeIsolated { event("w") }
        }
        let did = center.addObserver(
            forName: NSTextStorage.didProcessEditingNotification, object: ink, queue: nil
        ) {
            _ in MainActor.assumeIsolated { event("d") }
        }
        let notice = center.addObserver(
            forName: NSTextView.didChangeSelectionNotification, object: view, queue: nil
        ) {
            _ in MainActor.assumeIsolated { event("n") }
        }
        defer {
            for token in [will, did, notice] { center.removeObserver(token) }
            view.studyStorage = nil
            view.studyStored = nil
        }
        if change == .key {
            let serial = session.inputRevision
            try host.pressKey(.rightArrow, modifiers: .shift)
            try #require(initial.observe(view) == start)
            try host.pressKey(.return)
            try #require(session.inputRevision == serial + 2)
        } else if change.live {
            try gate.emit(in: session)
        } else {
            try host.resize(to: change.startsWide ? small : large)
            if !change.startsWide { try #require(view.columns > width + 9) }
            if change.roundTrip || change.race {
                trace.append("m" + wide.observe(view))
                if change.roundTrip {
                    try wide.check(pane)
                    if change == .rechoose {
                        // Same position and affinity while unwrapped, no selection notification.
                        view.setSelectedRange(
                            wide.selection("P"), affinity: .downstream, stillSelecting: true)
                        trace.append("r" + wide.observe(view))
                    }
                    try host.resize(to: small)
                } else {
                    try #require(view.displayedRevision != session.liveRevision)
                }
            }
        }
        if change == .quiet {
            try await host.waitUntil("draw of identical text", timeout: .seconds(8)) {
                session.liveRevision != revision && view.displayedRevision == session.liveRevision
                    && !session.studyReceiving.withLock { $0 } && !session.output.studyDrawing
            }
        } else if change.live || change.race {
            try await settle(result)
        }
        try #require(injected == (change.phase != nil) && nested == (change == .nested))
        try final.check(pane)
        try #require((view.columns == width) == final.wrapped && view.textStorage === ink)
        if change.live {
            let changed = [.identical, .quiet, .changed, .preserved, .overwritten].contains(change)
            try #require(session.machine.sharesViewportRows(4..<6, with: prior) == !changed)
            try #require(session.machine.sharesViewportRows(1..<3, with: prior) == (change != .other))
        }
        let last = final.observe(view)
        if view.selectedRanges.count == 1 && view.selectedRange().length > 0 {
            let snap = try pane.element.textSelection
            try #require(
                snap.nativeAffinity == view.selectionAffinity
                    && snap.range == view.accessibilitySelectedTextRange())
            try #require(
                snap.text.utf16.elementsEqual((final.logical as NSString).substring(with: snap.range).utf16))
        } else if view.selectedRange().length == 0 {
            do {
                _ = try pane.element.textSelection
                Issue.record("Missing AX text accepted")
            } catch let error as AppKitTestError { try #require(error.reason == .unsupported) }
        }
        try watch.verify()
        try host.checkIsolation()
        print("ATL reflow \(mode.rawValue) \(change.rawValue) \(last) events=\(trace.joined(separator:","))")
    }
}
