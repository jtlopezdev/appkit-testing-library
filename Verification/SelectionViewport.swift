// SPDX-FileCopyrightText: 2026 AppKitTesting contributors
// SPDX-License-Identifier: MPL-2.0

import AppKit
import AppKitTesting

// Hold scrolling fixed. Distinguish clipped text with glyph layout from
// text at the same offset that TextKit has yet to lay out.
@main @MainActor
private struct SelectionViewport {
    enum Layout: String, CaseIterable { case cold, partial, complete }
    struct Failure: Error { let reason: String }

    static func main() {
        _ = NSApplication.shared
        do {
            for layout in Layout.allCases {
                var trials = 0
                var moves = 0
                var secondary = 0
                for (start, end) in [(0, 1), (0, 998), (998, 999), (998, 0), (998, 998)] {
                    for add in [false, true] where !add || start < end {
                        // Witness the intermediate state in a separate editor.
                        // Repeat with no reads by the writer between calls.
                        for witness in [true, false] {
                            let seen = try autoreleasepool {
                                try run(layout, start, end, add: add, witness: witness)
                            }
                            trials += 1
                            if !witness && seen {
                                if add { secondary += 1 } else { moves += 1 }
                            }
                        }
                    }
                }
                print("Viewport \(layout.rawValue) \(trials) trials \(moves) moves \(secondary) additions")
            }
            print("Completed viewport study.")
        } catch {
            print("Viewport study failed", error)
            exit(1)
        }
    }

    static func run(_ layout: Layout, _ start: Int, _ end: Int, add: Bool, witness: Bool) throws -> Bool {
        let frame = NSRect(x: 0, y: 0, width: 500, height: 120)
        let view = NSTextView(usingTextLayoutManager: false)
        view.isVerticallyResizable = false
        view.isHorizontallyResizable = false
        view.frame = NSRect(x: 0, y: 0, width: frame.width, height: 30_000)
        view.isEditable = false
        view.isSelectable = true
        view.wantsLayer = true
        let scroller = NSScrollView(frame: frame)
        scroller.documentView = view
        let host = try AppKitHost(scroller, size: frame.size)
        defer { host.close() }
        let line = "a🦊e\u{301}界x🦊\n"
        let seed = String(repeating: line, count: 1_000)
        view.textStorage?.setAttributedString(NSAttributedString(string: seed))
        let item = try host.byRole(.textArea).exactlyOne()
        guard let window = view.window, window.makeFirstResponder(view), let layer = view.layer,
            view.textLayoutManager == nil, let manager = view.layoutManager,
            let container = view.textContainer
        else { throw Failure(reason: "Missing backed TextKit 1 editor") }
        let first = NSRange(location: start * line.utf16.count + 1, length: 2)
        let other = NSRange(location: end * line.utf16.count + 1, length: 2)
        let middle = add ? [first, other] : [other]
        view.setSelectedRange(first, affinity: .downstream, stillSelecting: false)
        let top = scroller.contentView.bounds
        switch layout {
        case .cold: break
        case .partial: manager.ensureLayout(forBoundingRect: view.visibleRect, in: container)
        case .complete: manager.ensureLayout(for: container)
        }
        let extent = manager.firstUnlaidCharacterIndex()
        let limit = seed.utf16.count
        let valid =
            switch layout {
            case .cold: extent == 0
            case .partial: extent >= 2 * line.utf16.count && extent <= 998 * line.utf16.count
            case .complete: extent == limit
            }
        let original = try item.textSelection
        guard valid, !manager.allowsNonContiguousLayout, top.minY == 0, top.height == frame.height,
            original.range == first, original.text == "🦊", original.nativeAffinity == .downstream
        else { throw Failure(reason: "Unexpected layout, viewport or selection in \(layout)") }
        var notices = 0
        let notify: @MainActor @Sendable () -> Void = { notices += 1 }
        let center = NotificationCenter.default
        let token = center.addObserver(
            forName: NSTextView.didChangeSelectionNotification, object: view, queue: nil
        ) { _ in MainActor.assumeIsolated { notify() } }
        defer { center.removeObserver(token) }
        let values = middle.map { NSValue(range: $0) }
        func move() throws {
            guard manager.firstUnlaidCharacterIndex() == extent, scroller.contentView.bounds == top
            else { throw Failure(reason: "Preparation moved the viewport or changed layout") }
            view.setSelectedRanges(values, affinity: .downstream, stillSelecting: true)
            if witness {
                guard view.selectedRanges.map(\.rangeValue) == middle, view.selectionAffinity == .downstream
                else { throw Failure(reason: "Missing intermediate selection") }
            }
            view.setSelectedRange(first, affinity: .downstream, stillSelecting: true)
        }
        var seen = false
        if witness {
            try move()
        } else {
            let samples = try item.sampleSelection(during: move)
            seen = samples.observedRangeChange
            let expected =
                start != end && (layout == .complete || (layout == .partial && min(start, end) == 0))
            guard seen == expected, !samples.observedAffinityChange, !seen || samples.intermediateCount > 0
            else { throw Failure(reason: "Unexpected \(layout) \(start) to \(end) add=\(add) \(samples)") }
        }
        guard notices == 0, window.firstResponder === view, view.layer === layer,
            view.textLayoutManager == nil, view.layoutManager === manager, try item.textSelection == original,
            view.selectedRanges.map(\.rangeValue) == [first], view.string.utf16.elementsEqual(seed.utf16),
            manager.firstUnlaidCharacterIndex() == extent, scroller.contentView.bounds == top
        else { throw Failure(reason: "Unexpected notification or changed editor after the operation") }
        try host.checkIsolation()
        return seen
    }
}
