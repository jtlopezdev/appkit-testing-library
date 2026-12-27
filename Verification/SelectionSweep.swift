// SPDX-FileCopyrightText: 2026 AppKitTesting contributors
// SPDX-License-Identifier: MPL-2.0

import AppKit
import AppKitTesting

// Each hook runs after AppKit formed the answer, before the reader sees it.
// Only the reporting study instruments the native tracking setter.
private final class SweepEditor: NSTextView {
    var returning: ((String) -> Void)?
    #if !SAMPLING
        var changes = 0
        var reporting = false
    #endif

    override func isAccessibilitySelectorAllowed(_ selector: Selector) -> Bool {
        let result = super.isAccessibilitySelectorAllowed(selector)
        returning?("permission-" + NSStringFromSelector(selector))
        return result
    }

    override func accessibilityLabel() -> String? {
        let result = super.accessibilityLabel()
        returning?("label")
        return result
    }

    override func accessibilityValue() -> String? {
        let result = super.accessibilityValue()
        returning?("value")
        return result
    }

    override func accessibilitySelectedTextRange() -> NSRange {
        let result = super.accessibilitySelectedTextRange()
        returning?("range")
        return result
    }

    override func accessibilitySelectedText() -> String? {
        let result = super.accessibilitySelectedText()
        returning?("text")
        return result
    }

    override var selectedRanges: [NSValue] {
        get {
            let result = super.selectedRanges
            returning?("native")
            return result
        }
        set { super.selectedRanges = newValue }
    }

    override var selectionAffinity: NSSelectionAffinity {
        let result = super.selectionAffinity
        returning?("affinity")
        return result
    }

    #if !SAMPLING
        override func setSelectedRanges(
            _ ranges: [NSValue], affinity: NSSelectionAffinity, stillSelecting: Bool
        ) {
            let previous = super.selectedRanges
            let side = super.selectionAffinity
            super.setSelectedRanges(ranges, affinity: affinity, stillSelecting: stillSelecting)
            if previous != super.selectedRanges || side != super.selectionAffinity {
                changes += 1
                #if !BASELINE
                    if reporting { Element.TextSelection.reportChange(in: self) }
                #endif
            }
        }
    #endif
}

@main @MainActor
private struct SelectionSweep {
    enum Mode: String {
        case plain, reported, clean, pending, backed, dirty
    }

    enum Change: String, CaseIterable {
        case range, secondary, affinity, same
    }

    struct Trial {
        let path: [String]
        var rangeChanged = false
        var affinityChanged = false
    }

    struct Failure: Error {
        let reason: String
    }

    static func main() {
        _ = NSApplication.shared
        do {
            for textKit2 in [false, true] {
                let engine = textKit2 ? "TK2" : "TK1"
                let path = try read(textKit2, mode: .plain).path
                let callbacks = Set(path.map { $0.components(separatedBy: "-")[0] })
                guard callbacks.isSuperset(of: ["permission", "label", "value", "range", "text"]) else {
                    throw Failure(reason: "Missing accessibility callbacks in \(engine)")
                }
                #if !BASELINE
                    guard callbacks.isSuperset(of: ["native", "affinity"]) else {
                        throw Failure(reason: "Missing native samples in \(engine)")
                    }
                #endif
                #if SAMPLING
                    for mode in [Mode.clean, .pending] {
                        guard try read(textKit2, mode: mode).path == path else {
                            throw Failure(reason: "Observation changed the uninterrupted callback path")
                        }
                        try sweep(textKit2, engine, path: path, mode: mode)
                    }
                    let layered = try read(textKit2, mode: .plain, backed: true).path
                    guard layered == path else { throw Failure(reason: "Backing changed the callback path") }
                    for mode in [Mode.backed, .dirty] {
                        guard try read(textKit2, mode: mode, backed: true).path == layered else {
                            throw Failure(reason: "Observation changed the backed callback path")
                        }
                        try sweep(textKit2, engine, path: layered, mode: mode, backed: true)
                    }
                #else
                    try sweep(textKit2, engine, path: path, mode: .plain)
                    #if !BASELINE
                        try sweep(textKit2, engine, path: path, mode: .reported)
                    #endif
                #endif
            }
            #if SAMPLING
                try hosting()
            #endif
            print("Completed both selection sweeps.")
        } catch {
            print("Selection sweep failed", error)
            exit(1)
        }
    }

    static func sweep(_ textKit2: Bool, _ engine: String, path: [String], mode: Mode, backed: Bool = false)
        throws
    {
        #if SAMPLING
            var ranges = 0
            var affinities = 0
        #else
            var moves = 0
        #endif
        var unchanged = 0
        for change in Change.allCases {
            for index in path.indices {
                do {
                    try autoreleasepool {
                        let reached = try read(
                            textKit2, mode: mode, backed: backed, change: change, index: index)
                        guard reached.path == Array(path[...index]) else {
                            throw Failure(reason: "Did not reproduce the original callback path")
                        }
                        if change == .same { unchanged += 1 }
                        #if SAMPLING
                            if reached.rangeChanged { ranges += 1 }
                            if reached.affinityChanged { affinities += 1 }
                        #else
                            if change != .same { moves += 1 }
                        #endif
                    }
                } catch {
                    print(engine, change.rawValue, mode.rawValue, "callback", index + 1, path[index])
                    throw error
                }
            }
        }
        #if SAMPLING
            print(
                "\(engine) \(mode.rawValue) \(path.count) positions \(ranges) ranges \(affinities) affinities \(unchanged) unchanged"
            )
        #else
            let verdict = mode == .reported ? "rejected" : "accepted"
            print(
                "\(engine) \(mode.rawValue) \(path.count) positions \(moves) returns \(verdict) \(unchanged) unchanged accepted"
            )
        #endif
    }

    static func read(
        _ textKit2: Bool, mode: Mode, backed: Bool = false, change: Change = .same, index: Int? = nil
    ) throws -> Trial {
        let view = SweepEditor(usingTextLayoutManager: textKit2)
        if backed {
            view.isVerticallyResizable = false
            view.wantsLayer = true
        }
        let word = "🦊e\u{301}界"
        let first = NSRange(location: 0, length: word.utf16.count)
        let other = NSRange(location: first.length + 1, length: first.length)
        view.string = word + "\n" + word
        view.setAccessibilityLabel("Message")
        let host = try AppKitHost(view)
        defer { host.close() }
        let item = try host.byRole(.textArea, name: "Message").exactlyOne()
        try item.focus()
        view.setSelectedRange(first, affinity: .downstream, stillSelecting: false)
        #if SAMPLING
            if backed { _ = try item.sampleDrawing() }
        #endif
        let original = try item.textSelection
        let layer = view.layer
        guard (layer != nil) == backed else { throw Failure(reason: "Unexpected layer") }
        guard original.range == first, original.text.utf16.elementsEqual(word.utf16) else {
            throw Failure(reason: "Wrong starting selection")
        }

        var path = [String]()
        var notices = 0
        let notice: @MainActor @Sendable () -> Void = { notices += 1 }
        let center = NotificationCenter.default
        let token = center.addObserver(
            forName: NSTextView.didChangeSelectionNotification, object: view, queue: nil
        ) { _ in MainActor.assumeIsolated { notice() } }
        defer {
            center.removeObserver(token)
            view.returning = nil
        }
        var observed = false
        #if !SAMPLING
            view.reporting = mode == .reported
            view.changes = 0
        #endif
        let interrupt = { (name: String) in
            path.append(name)
            guard index == path.count - 1 else { return }
            view.returning = nil
            // Make layout pending immediately before the fault, after
            // traversal has had its chance to lay out the text view.
            if mode == .pending || mode == .dirty { view.needsLayout = true }
            if mode == .dirty { view.setNeedsDisplay(view.bounds) }
            if let layer, view.layer !== layer || layer.needsDisplay() != (mode == .dirty) { return }
            let ranges: [NSRange]
            switch change {
            case .range: ranges = [other]
            case .secondary: ranges = [first, other]
            case .affinity, .same: ranges = [first]
            }
            let side: NSSelectionAffinity = change == .affinity ? .upstream : .downstream
            view.setSelectedRanges(ranges.map { NSValue(range: $0) }, affinity: side, stillSelecting: true)
            observed = view.selectedRanges.map(\.rangeValue) == ranges && view.selectionAffinity == side
            view.setSelectedRange(first, affinity: .downstream, stillSelecting: true)
        }
        func measure() throws {
            view.returning = interrupt
            defer { view.returning = nil }
            let shouldReject = mode == .reported && change != .same
            do {
                let read = try item.textSelection
                guard !shouldReject && read == original else { throw Failure(reason: "Unexpected success") }
            } catch let failure as AppKitTestError where shouldReject && failure.reason == .stale {
                // Only this exact refusal counts as a detection.
            }
        }
        #if SAMPLING
            var rangesSeen = false
            var sideSeen = false
            if mode == .plain {
                try measure()
            } else {
                let samples = try item.sampleSelection(during: measure)
                rangesSeen = samples.observedRangeChange
                sideSeen = samples.observedAffinityChange
                // The read itself must still return the original snapshot.
                // Check each signal independently against the measured profile.
                let ranges = change == .range || change == .secondary
                let side = change == .affinity && textKit2 && (mode == .clean || mode == .backed)
                guard samples.observedRangeChange == ranges, samples.observedAffinityChange == side,
                    (!ranges && !side) || samples.intermediateCount > 0
                else { throw Failure(reason: "Unexpected native samples \(samples)") }
            }
        #else
            let rangesSeen = false
            let sideSeen = false
            try measure()
            guard view.changes == (change == .same ? 0 : 2) else {
                throw Failure(reason: "Unexpected number of installed changes")
            }
        #endif
        guard observed == (index != nil), notices == 0, view.layer === layer,
            view.selectedRanges.map(\.rangeValue) == [first], view.selectionAffinity == .downstream,
            try item.textSelection == original, (view.textLayoutManager != nil) == textKit2
        else { throw Failure(reason: "Incomplete move, notification or invalid follow-up") }
        if index != nil { view.setSelectedRange(first, affinity: .downstream, stillSelecting: false) }
        try host.checkIsolation()
        return Trial(path: path, rangeChanged: rangesSeen, affinityChanged: sideSeen)
    }
}

#if SAMPLING
    // Keep glyph layout fixed. Vary ownership and backing separately, and
    // check whether a prior offscreen drawing sample changes the experiment.
    extension SelectionSweep {
        enum Movement: String, CaseIterable {
            case range, affinity, caret, caretAffinity, same
        }

        static func hosting() throws {
            var trials = 0
            var rangeMoves = 0
            var caretMoves = 0
            var caretSides = 0
            for borrowed in [false, true] {
                for layer in [false, true] {
                    for drawing in [false, true] {
                        for move in Movement.allCases {
                            do {
                                let samples = try hosted(move, borrowed, layer, drawing)
                                if samples.observedRangeChange {
                                    if move == .caret { caretMoves += 1 } else { rangeMoves += 1 }
                                }
                                if samples.observedAffinityChange { caretSides += 1 }
                                trials += 1
                            } catch {
                                print(
                                    "Hosting", move.rawValue, "borrowed", borrowed, "layer", layer, "drawing",
                                    drawing)
                                throw error
                            }
                        }
                    }
                }
            }
            print(
                "Hosting \(trials) trials \(rangeMoves) ranges \(caretMoves) carets \(caretSides) caret-affinities"
            )
        }

        static func hosted(_ move: Movement, _ borrowed: Bool, _ layer: Bool, _ drawing: Bool) throws
            -> Element.SelectionSamples
        {
            let frame = NSRect(x: 0, y: 0, width: 500, height: 120)
            let view = NSTextView(usingTextLayoutManager: false)
            view.frame = frame
            view.isEditable = false
            view.isSelectable = true
            view.isVerticallyResizable = false
            view.isHorizontallyResizable = false
            view.wantsLayer = layer
            let window =
                borrowed
                ? NSWindow(contentRect: frame, styleMask: .titled, backing: .buffered, defer: false) : nil
            window?.isReleasedWhenClosed = false
            defer { window?.close() }
            let host: AppKitHost
            if let window {
                window.contentView = view
                host = try AppKitHost(window: window)
            } else {
                host = try AppKitHost(view, size: frame.size)
            }
            defer { host.close() }
            let seed = "a🦊e\u{301}界x🦊"
            view.textStorage?.setAttributedString(NSAttributedString(string: seed))
            let item = try host.byRole(.textArea).exactlyOne()
            guard view.window?.makeFirstResponder(view) == true else {
                throw Failure(reason: "Missing editor")
            }
            let point = move == .caret || move == .caretAffinity
            let first = NSRange(location: 1, length: point ? 0 : 2)
            let other = move == .range || move == .caret ? NSRange(location: 7, length: first.length) : first
            let side: NSSelectionAffinity =
                move == .affinity || move == .caretAffinity ? .upstream : .downstream
            view.setSelectedRange(first, affinity: .downstream, stillSelecting: false)
            guard view.textLayoutManager == nil, let manager = view.layoutManager,
                let container = view.textContainer
            else { throw Failure(reason: "Expected TextKit 1") }
            manager.ensureLayout(for: container)
            guard manager.firstUnlaidCharacterIndex() == seed.utf16.count, (view.layer != nil) == layer
            else { throw Failure(reason: "Unexpected starting layout or layer") }
            if drawing { _ = try item.sampleDrawing() }
            let backed = view.layer != nil
            let original = try item.textSelection
            guard backed == (layer || drawing), original.range == first,
                original.nativeAffinity == .downstream,
                manager.firstUnlaidCharacterIndex() == seed.utf16.count
            else { throw Failure(reason: "Unexpected baseline after preparation") }
            let samples = try item.sampleSelection {
                view.setSelectedRange(other, affinity: side, stillSelecting: true)
                guard view.selectedRanges.map(\.rangeValue) == [other], view.selectionAffinity == side
                else { throw Failure(reason: "Missing intermediate selection") }
                view.setSelectedRange(first, affinity: .downstream, stillSelecting: true)
            }
            guard try item.textSelection == original, view.selectedRanges.map(\.rangeValue) == [first],
                view.selectionAffinity == .downstream, view.string.utf16.elementsEqual(seed.utf16),
                manager.firstUnlaidCharacterIndex() == seed.utf16.count, (view.layer != nil) == backed
            else { throw Failure(reason: "Selection, contents, layout or backing changed") }
            let ranges = move == .range || (move == .caret && !borrowed)
            let affinity = move == .caretAffinity && !borrowed
            guard samples.observedRangeChange == ranges, samples.observedAffinityChange == affinity,
                (!ranges && !affinity) || samples.intermediateCount > 0
            else { throw Failure(reason: "Unexpected hosting profile \(samples)") }
            try host.checkIsolation()
            return samples
        }
    }
#endif
