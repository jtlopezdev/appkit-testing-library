// SPDX-FileCopyrightText: 2026 AppKitTesting contributors
// SPDX-License-Identifier: MPL-2.0

// An experiment installed only in a disposable Moon Rabbit export.
import AppKit
import MoonPrism

@MainActor
enum ReflowMode: String, CaseIterable {
    case control, staged, spelling, guarded, restored
    static var current = Self.guarded
    static var enabled: Bool { current != .control && current != .restored }
}

// Keep the old model by value. The session must identify a
// pure resize under the same lock as the geometry change and frame capture.
@MainActor
struct ReflowSource {
    let old: LiveSession
    let next: LiveSession
    let resizing: Bool

    init?(before: LiveSession, after: LiveSession, shown: UInt64?, resizedFrom: UInt64?) {
        guard ReflowMode.enabled, let shown, before.phase == .running, after.phase == .running,
            before.rows == after.rows, before.historyCount == 0, after.historyCount == 0,
            !before.alternate, !after.alternate, before.scrolledBack == 0, after.scrolledBack == 0,
            !before.viewportClips.contains(where: { $0.start || $0.end }),
            !after.viewportClips.contains(where: { $0.start || $0.end })
        else { return nil }
        old = before
        next = after
        resizing = before.size != after.size && resizedFrom == shown
    }

    // Removing a soft newline collapses two physical insertion points
    // into one. Even downstream affinity is possible on the earlier side.
    func earlier(_ ranges: [NSValue], from input: String) -> Bool {
        guard ranges.count == 1, let r = ranges.first?.rangeValue, r.length == 0,
            r.location < input.utf16.count
        else { return false }
        let reading = PrismViewReading(input, joins: old.viewportJoins)
        return reading.logical(r) == reading.logical(NSRange(location: r.location + 1, length: 0))
    }

    // Physical row intervals, indexed by hard line. Compare the entire
    // source line, including both halves of any wrap outside the selection.
    private func groups(_ page: LiveSession) -> [Range<Int>] {
        let joins = page.viewportJoins
        let starts = joins.indices.filter { !joins[$0] }
        return zip(starts, starts.dropFirst() + [joins.count]).map { $0..<$1 }
    }

    func translated(
        _ ranges: [NSValue], affinity: NSSelectionAffinity, from input: String,
        to output: String, live: LiveSession, earlier: Bool = false
    ) -> [NSValue]? {
        guard resizing || old.size == next.size, !input.contains("�"), !output.contains("�") else {
            return nil
        }
        let from = PrismViewReading(input, joins: old.viewportJoins)
        let to = PrismViewReading(output, joins: next.viewportJoins)
        let before = groups(old)
        let after = groups(next)
        var proposed: [NSValue] = []
        for range in ranges.map(\.rangeValue) {
            guard Range(range, in: input) != nil else { return nil }
            let span = from.logical(range)
            guard (range.length == 0) == (span.length == 0),
                Range(span, in: from.text as String) != nil
            else { return nil }
            let first = from.line(for: span.location)
            let last = from.line(for: NSMaxRange(span))
            guard first <= last, before.indices.contains(last), after.indices.contains(last) else {
                return nil
            }
            for index in first...last {
                let a = from.range(forLine: index)
                let b = to.range(forLine: index)
                guard let prior = from.string(in: a), let current = to.string(in: b),
                    !prior.isEmpty, prior != "\n", prior.utf16.elementsEqual(current.utf16)
                else { return nil }
                if ReflowMode.current != .spelling {
                    guard
                        resizing
                            || (before[index] == after[index]
                                && next.sharesViewportRows(after[index], with: old)),
                        live.sharesViewportRows(after[index], with: next)
                    else { return nil }
                }
            }
            let shift = to.range(forLine: first).location - from.range(forLine: first).location
            let target = NSRange(location: span.location + shift, length: span.length)
            guard var placed = to.physical(target) else { return nil }
            if placed.length == 0, earlier || affinity == .upstream, placed.location > 0 {
                let earlier = NSRange(location: placed.location - 1, length: 0)
                if to.logical(earlier) == target { placed = earlier }
            }
            guard Range(placed, in: output) != nil, to.logical(placed) == target,
                proposed.last.map({ NSMaxRange($0.rangeValue) < placed.location }) ?? true
            else { return nil }
            proposed.append(NSValue(range: placed))
        }
        return proposed.isEmpty ? nil : proposed
    }
}

// Only the test terminal uses this TextKit 1 layout manager. The storage
// notifications run before this method. A scoped proposal is never armed
// while their observers are executing or for an attribute-only edit.
final class ReflowLayout: NSLayoutManager {
    weak var terminal: PrismTerminalView?
    override func processEditing(
        for storage: NSTextStorage, edited mask: NSTextStorageEditActions,
        range: NSRange, changeInLength delta: Int, invalidatedRange invalidated: NSRange
    ) {
        if mask.contains(.editedCharacters) {
            MainActor.assumeIsolated { [terminal] in
                if let terminal, terminal.projection == terminal.presentation,
                    range.location == 0, range.length == terminal.textStorage?.length
                {
                    terminal.adjustment = range.length
                }
            }
        }
        defer { MainActor.assumeIsolated { [terminal] in terminal?.adjustment = nil } }
        super.processEditing(
            for: storage, edited: mask, range: range, changeInLength: delta, invalidatedRange: invalidated)
    }
}

extension PrismTerminalView {
    func installReflowLayout() {
        guard ReflowMode.enabled else { return }
        let manager = ReflowLayout()
        textContainer?.replaceLayoutManager(manager)
        manager.terminal = self
    }

    // An intact attributed prefix before the changed row needs no native
    // selection request. Preserve whatever tracking state AppKit holds.
    private func unchangedPrefix(_ storage: NSTextStorage, _ next: NSAttributedString) -> Int {
        let a = storage.string.utf16
        let b = next.string.utf16
        var end = 0
        for (index, pair) in zip(a, b).enumerated() {
            if pair.0 != pair.1 { break }
            if pair.0 == 10 { end = index + 1 }
        }
        let prefix = NSRange(location: 0, length: end)
        return storage.attributedSubstring(from: prefix).isEqual(to: next.attributedSubstring(from: prefix))
            ? end : 0
    }

    // A rewrite can leave the entire painted frame unchanged. No
    // text-storage notifications will arrive to invalidate the selection.
    func checkRetainedRows(_ source: ReflowSource) {
        guard ReflowMode.current == .guarded, selectionDrag == .idle, let storage = textStorage,
            let live = fileSession?.sampleForFind().0
        else { return }
        let ranges = selectedRanges
        if source.translated(
            ranges, affinity: selectionAffinity, from: storage.string, to: storage.string, live: live,
            earlier: earlierSide || source.earlier(ranges, from: storage.string)) == nil
        {
            earlierSide = false
            selectedReferenceWatch = nil
            let zero = NSRange(location: 0, length: 0)
            if ranges.count != 1 || selectedRange() != zero { setSelectedRange(zero) }
        }
    }

    func project(_ source: ReflowSource, storage: NSTextStorage, next: NSAttributedString) {
        let current = presentation
        let ticket = selectionTicket
        let original = selectedRanges
        let earlier =
            ReflowMode.current == .guarded && (earlierSide || source.earlier(original, from: storage.string))
        let affinity = selectionAffinity
        let pending = fileSession?.sampleForFind().0
        let chosen = pending.flatMap {
            source.translated(
                original, affinity: affinity, from: storage.string, to: next.string, live: $0,
                earlier: earlier)
        }
        let prefix = unchangedPrefix(storage, next)
        guard current == presentation, textStorage === storage, ticket == selectionTicket else { return }
        if chosen != original || selectedReferenceWatch?.range != chosen?.first?.rangeValue {
            selectedReferenceWatch = nil
        }
        if ReflowMode.current != .staged, let chosen, chosen == original,
            let range = chosen.last?.rangeValue, NSMaxRange(range) < prefix
        {
            let old = NSRange(location: prefix, length: storage.length - prefix)
            let remaining = NSRange(location: prefix, length: next.length - prefix)
            storage.replaceCharacters(in: old, with: next.attributedSubstring(from: remaining))
            return
        }
        let desired = chosen ?? [NSValue(range: NSRange(location: 0, length: 0))]
        let previous = projection
        projection = ReflowMode.current == .staged ? nil : current
        defer { projection = previous }
        storage.beginEditing()
        defer { storage.endEditing() }
        storage.setAttributedString(next)
        guard current == presentation, textStorage === storage, ticket == selectionTicket else { return }
        earlierSide = earlier && chosen != nil
        if desired == original { return }
        setSelectedRanges(desired, affinity: chosen == nil ? .downstream : affinity, stillSelecting: false)
        // A nested setter, including a silent same-range reassertion,
        // already retired this association before the setter returned.
        if current == presentation, selectionTicket == ticket &+ 1, selectedRanges == desired {
            earlierSide = earlier && chosen != nil
        }
    }
}
