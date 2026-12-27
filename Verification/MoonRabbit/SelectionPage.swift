// SPDX-FileCopyrightText: 2026 AppKitTesting contributors
// SPDX-License-Identifier: MPL-2.0

import AppKit
import AppKitTesting
import Testing

@testable import MoonRabbit

struct Span {
    let native: [NSRange]
    let logical: [NSRange]
    let text: String?
}

// Compose the grid from the child script, including a literal hard newline,
// two soft wraps and a source separator that uses a placeholder in TextKit.
// Only ASCII precedes each forced wrap. No Unicode display-width estimate.
@MainActor
struct SelectionPage {
    static func waitForTail(_ fixture: HostedTerminal) async throws {
        let pane = fixture.left
        let session = try #require(pane.terminal.fileSession)
        try await fixture.host.waitUntil("last PTY draw", timeout: .seconds(8)) {
            pane.output.hasSuffix("ready-tail\n") && !session.studyReceiving.withLock { $0 }
                && !session.output.studyDrawing
        }
    }

    static let command = """
        /usr/bin/jot 3200
        set -- $(/bin/stty size)
        printf '%0*dAB🦊e\u{301}界XY\\n' "$(($2 - 2))" 0
        echo 'hard 👩🏽‍💻 👩🏽‍💻 Å Å \u{2028}'
        printf '%0*dAB🦊e\u{301}界XY\\n' "$(($2 - 2))" 0
        echo 'qold qmid qend qzfirst qzsecond qzthird'
        echo ready-tail
        """
    let rows: [String]
    let joins: [Bool]
    let logical: String
    let physical: String
    let transcript: String
    let columns: Int
    let presentation: UInt64
    let revision: UInt64
    let mutation: UInt64
    let spans: [String: Span]

    init(_ pane: HostedPane) throws {
        let view = pane.terminal
        let session = try #require(view.fileSession)
        try #require((12...500).contains(view.rows) && view.columns >= 40)
        columns = view.columns
        presentation = view.presentation
        revision = session.liveRevision
        mutation = session.sampleForFind().1
        let prefix = ["latest line"] + (1...3200).map(String.init)
        let edge = String(repeating: "0", count: view.columns - 2) + "AB"
        let rest = "🦊e\u{301}界XY"
        let middle = "hard 👩🏽‍💻 👩🏽‍💻 Å Å \u{2028}"
        let tail = ["qold qmid qend qzfirst qzsecond qzthird", "ready-tail", ""]
        let wide = [edge + rest, middle, edge + rest]
        transcript = (prefix + wide + tail).joined(separator: "\n") + "\n"
        let top = Array(prefix.suffix(view.rows - 8))
        rows = top + [edge, rest, middle, edge, rest] + tail
        joins = rows.indices.map { $0 == top.count + 1 || $0 == top.count + 4 }
        physical = rows.joined(separator: "\n").replacingOccurrences(of: "\u{2028}", with: "\u{FFFD}")
        logical = (top + wide + tail).joined(separator: "\n")

        let raw = physical as NSString
        let ax = logical as NSString
        var entries: [String: Span] = [:]
        func add(_ code: String, _ value: String, native: String? = nil, last: Bool = false, take: Int? = nil)
            throws
        {
            let options: NSString.CompareOptions = last ? [.literal, .backwards] : [.literal]
            var n = raw.range(of: native ?? value, options: options)
            var l = ax.range(of: value, options: options)
            try #require(n.location != NSNotFound && l.location != NSNotFound)
            if let take {
                n.length = take
                l.length = take
            }
            entries[code] = Span(native: [n], logical: [l], text: ax.substring(with: l))
        }
        for (key, last) in [("A", false), ("B", true)] {
            try add(key, "AB🦊e\u{301}界", native: "AB\n🦊e\u{301}界", last: last)
        }
        try add("H", "XY\nhard")
        try add("J", "👩🏽‍💻")
        try add("K", "👩🏽‍💻", last: true)
        try add("D", "e\u{301}", last: true)
        try add("U", "Å")
        try add("P", "\u{2028}", native: "\u{FFFD}")
        try add("L", "AB", last: true)
        try add("T", "🦊", last: true)
        let j = try #require(entries["J"])
        let b = try #require(entries["B"])
        entries["M"] = Span(
            native: j.native + b.native, logical: j.logical + b.logical, text: "👩🏽‍💻\nAB🦊e\u{301}界")
        let wrap = NSRange(location: b.logical[0].location + 2, length: 0)
        let gap = b.native[0].location + 2
        entries["I"] = Span(
            native: [NSRange(location: gap - 1, length: 0)],
            logical: [NSRange(location: wrap.location - 1, length: 0)], text: nil)
        entries["C"] = Span(native: [NSRange(location: gap + 1, length: 0)], logical: [wrap], text: nil)
        entries["S"] = Span(native: [NSRange(location: gap, length: 1)], logical: [wrap], text: "")
        for (key, n, l) in [("0", 0, 0), ("E", raw.length, ax.length)] {
            entries[key] = Span(
                native: [NSRange(location: n, length: 0)], logical: [NSRange(location: l, length: 0)],
                text: nil)
        }
        let words = ["qold", "qmid", "qend", "qzfirst", "qzsecond", "qzthird"]
        for (index, word) in words.enumerated() {
            try add("Q\(index + 1)", word, take: index < 3 ? 1 : 2)
        }
        try add("Q7", "qzfirst", take: 1)
        try add("Q8", "qzsecond", take: 1)
        spans = entries
        try verify(in: pane)
    }

    func span(_ code: String) throws -> Span {
        try #require(spans[code])
    }

    func identify(_ view: PrismTerminalView) -> String {
        let native = view.selectedRanges.map(\.rangeValue)
        let logical = view.accessibilitySelectedTextRanges()?.map(\.rangeValue)
        guard let (key, span) = spans.first(where: { $0.value.native == native }) else {
            Issue.record("Unrecognized native ranges \(native)")
            return "?"
        }
        #expect(view.selectedRange() == span.native.first && logical == span.logical)
        #expect(view.accessibilitySelectedTextRange() == span.logical.first)
        #expect(view.selectedPlainText.map { Array($0.utf16) } == span.text.map { Array($0.utf16) })
        #expect(view.accessibilitySelectedText().map { Array($0.utf16) } == span.text.map { Array($0.utf16) })
        return key
    }

    func select(_ key: String, in view: PrismTerminalView, native: Bool = false) throws {
        let value = try span(key)
        if native {
            view.setSelectedRange(value.native[0])
        } else if value.logical.count > 1 {
            view.setAccessibilitySelectedTextRanges(value.logical.map { NSValue(range: $0) })
        } else {
            view.setAccessibilitySelectedTextRange(value.logical[0])
        }
        try #require(identify(view) == key)
    }

    func checkVisibleSelection(_ key: String, in pane: HostedPane) throws {
        let expected = try span(key)
        guard let text = expected.text, expected.logical.count == 1 else { return }
        let read = try pane.element.textSelection
        try #require(read.range == expected.logical[0] && read.text.utf16.elementsEqual(text.utf16))
    }

    func verify(in pane: HostedPane) throws {
        let view = pane.terminal
        let session = try #require(view.fileSession)
        let live = session.sampleForFind()
        try #require(view.presentation == presentation && session.liveRevision == revision)
        try #require(view.displayedRevision == revision && !view.restoringSelection && live.1 == mutation)
        try #require(
            view.string.utf16.elementsEqual(physical.utf16) && pane.output.utf16.elementsEqual(logical.utf16))
        try #require(view.joins == joins && view.rows == rows.count && view.columns == columns)
        let range = NSRange(location: 0, length: logical.utf16.count)
        try #require(
            view.accessibilityNumberOfCharacters() == range.length
                && view.accessibilityVisibleCharacterRange() == range)
        try #require(view.accessibilityString(for: range)?.utf16.elementsEqual(logical.utf16) == true)
        try #require(
            view.accessibilityAttributedString(for: range)?.string.utf16.elementsEqual(logical.utf16) == true)
        for machine in [live.0, session.machine] {
            try #require(machine.scrolledBack == 0 && machine.viewportJoins == joins)
            try #require(machine.export().utf16.elementsEqual(transcript.utf16))
            let lines = machine.viewport().map {
                $0.map(\.text).joined().trimmingCharacters(in: .whitespaces)
            }
            try #require(lines.map { Array($0.utf16) } == rows.map { Array($0.utf16) })
        }
    }
}

extension SelectionPage {
    func proposal(_ target: String, from first: Span) throws -> Span {
        if target == "X" {
            let other = try span("B")
            return Span(
                native: first.native + other.native, logical: first.logical + other.logical,
                text: "AB🦊e\u{301}界\nAB🦊e\u{301}界")
        }
        if target == "W" {
            // Including the layout newline after AB makes no difference in AX.
            var wider = first.native[0]
            wider.length += 1
            try #require((physical as NSString).substring(with: wider) == "AB\n")
            return Span(native: [wider], logical: first.logical, text: "AB")
        }
        return try span(target)
    }

    func check(_ span: Span, side: NSSelectionAffinity, in view: PrismTerminalView) {
        #expect(view.selectionAffinity == side)
        #expect(
            view.selectedRange() == span.native.first && view.selectedRanges.map(\.rangeValue) == span.native)
        #expect(view.accessibilitySelectedTextRange() == span.logical.first)
        #expect(view.accessibilitySelectedTextRanges()?.map(\.rangeValue) == span.logical)
        let units = span.text.map { Array($0.utf16) }
        #expect(view.selectedPlainText.map { Array($0.utf16) } == units)
        #expect(view.accessibilitySelectedText().map { Array($0.utf16) } == units)
    }
}
