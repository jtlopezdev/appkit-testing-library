// SPDX-FileCopyrightText: 2026 AppKitTesting contributors
// SPDX-License-Identifier: MPL-2.0

import AppKit
import AppKitTesting
import Testing

@testable import MoonRabbit

/// Use the original production selection getters and setters. Only the
/// independent witness run reads state between the two writes.
@MainActor
@Suite(.serialized)
struct LayerStudy {
    @Test func scenarios() async throws {
        for preparation in ["clean", "dirty"] {
            for mode in ["witness", "plain", "sampled", "restored"] {
                for (name, target) in [
                    ("idle", "A"), ("same", "A"), ("redraw", "A"), ("layout", "A"),
                    ("wrapped", "B"), ("emoji", "K"), ("decomposed", "D"),
                    ("multiple", "M"), ("separator", "S"), ("secondary", "X"),
                    ("affinity", "A"), ("seam", "W"), ("caret", "C"),
                    ("normalized", "E"), ("caretSide", "I"), ("combined", "B"),
                ] {
                    try await run(preparation, mode, name, target)
                }
            }
        }
    }

    fileprivate func run(
        _ preparation: String, _ mode: String, _ name: String, _ target: String,
        schedule: SelectionSchedule? = nil
    ) async throws {
        let fixture = try HostedTerminal(setup: SelectionPage.command)
        let pane = fixture.left
        let view = pane.terminal
        defer {
            view.clipboard.releaseGlobally()
            fixture.close()
        }
        // A settled PTY alone can precede the first backing layer. Wait for
        // AppKit to supply it, before checking the page or making any writes.
        try await fixture.host.waitUntil("terminal backing layer", timeout: .seconds(8)) {
            view.layer != nil
        }
        try await SelectionPage.waitForTail(fixture)
        let focus = try pane.element.watchFocus { view.fileSession }
        let page = try SelectionPage(pane)
        try #require(view.liveFind == nil && view.textLayoutManager == nil)
        let layer = try #require(view.layer)
        let delegate = layer.delegate
        let manager = try #require(view.layoutManager)
        let caret = name.hasPrefix("caret") || name == "normalized"
        let start = name == "caretSide" ? "I" : caret ? "E" : name == "seam" ? "L" : "A"
        let initial: NSSelectionAffinity = caret ? .downstream : .upstream
        let first = try page.span(start)
        let next = try page.proposal(target, from: first)
        let side: NSSelectionAffinity
        switch name {
        case "affinity", "combined": side = .downstream
        case "normalized", "caretSide": side = .upstream
        default: side = initial
        }
        view.setSelectedRange(first.native[0], affinity: initial, stillSelecting: false)
        try #require(page.identify(view) == start && view.selectionAffinity == initial)
        _ = try pane.element.sampleDrawing()
        if preparation == "dirty" { view.setNeedsDisplay(view.bounds) }
        let dirty = preparation == "dirty"
        let reference = view.watchSelectedReference(at: page.revision)
        try #require(view.layer === layer && layer.needsDisplay() == dirty)
        try #require(manager.firstUnlaidCharacterIndex() == page.physical.utf16.count)
        try page.checkVisibleSelection(start, in: pane)
        let ranges = next.native.map { NSValue(range: $0) }
        let home = first.native[0]
        let witness = mode == "witness"
        var notices = 0
        let notice: @MainActor @Sendable () -> Void = { notices += 1 }
        let center = NotificationCenter.default
        let token = center.addObserver(
            forName: NSTextView.didChangeSelectionNotification, object: view, queue: nil
        ) { _ in MainActor.assumeIsolated { notice() } }
        defer { center.removeObserver(token) }

        func write() throws {
            try #require(layer.needsDisplay() == dirty)
            if let schedule {
                try schedule.deliver {
                    guard name != "idle" else { return }
                    view.setSelectedRanges(ranges, affinity: side, stillSelecting: true)
                    if witness { page.check(next, side: name == "normalized" ? initial : side, in: view) }
                } restore: {
                    guard name != "idle" else { return }
                    view.setSelectedRange(home, affinity: initial, stillSelecting: true)
                }
                return
            }
            switch name {
            case "idle": return
            case "redraw": view.setNeedsDisplay(view.bounds)
            case "layout": view.needsLayout = true
            case "same": view.setSelectedRange(home, affinity: initial, stillSelecting: true)
            default:
                view.setSelectedRanges(ranges, affinity: side, stillSelecting: true)
                if witness { page.check(next, side: name == "normalized" ? initial : side, in: view) }
                view.setSelectedRange(home, affinity: initial, stillSelecting: true)
            }
        }

        let result: String
        if mode == "sampled" {
            let samples = try pane.element.sampleSelection(during: write)
            if samples.observedRangeChange || samples.observedAffinityChange {
                try #require(samples.intermediateCount > 0)
            }
            result = "range=\(samples.observedRangeChange) side=\(samples.observedAffinityChange)"
        } else {
            try write()
            result = "off"
        }
        let pending = layer.needsDisplay()
        let retained = view.selectedReferenceWatch === reference
        try #require(notices == 0)
        try #require(view.layer === layer && layer.delegate === delegate)
        try #require(view.textLayoutManager == nil && view.layoutManager === manager)
        try #require(manager.firstUnlaidCharacterIndex() == page.physical.utf16.count)
        try #require(page.identify(view) == start && view.selectionAffinity == initial)
        try page.checkVisibleSelection(start, in: pane)
        try page.verify(in: pane)
        try focus.verify()
        try fixture.host.checkIsolation()
        let group = schedule.map { "turns " + $0.rawValue } ?? "layer"
        print(
            "ATL \(group) \(preparation) \(mode) \(name) \(result) pending=\(pending) reference=\(retained)")
    }
}

// The writer determines the schedule before any observation starts.
// It neither installs an observer nor reports writes to the library.
@MainActor
@Suite(.serialized)
struct RunLoopStudy {
    @Test func scenarios() async throws {
        for schedule in SelectionSchedule.allCases {
            for preparation in ["clean", "dirty"] {
                for mode in ["witness", "plain", "sampled", "restored"] {
                    for (name, target) in [
                        ("idle", "A"), ("same", "A"), ("affinity", "A"), ("caret", "C"),
                        ("normalized", "E"), ("caretSide", "I"),
                    ] {
                        try await LayerStudy().run(preparation, mode, name, target, schedule: schedule)
                    }
                }
            }
        }
    }
}

private enum SelectionSchedule: String, CaseIterable {
    case adjacent, callback, siblings, entry, exit, separate, nested, otherMode

    @MainActor func deliver(_ move: @escaping @MainActor () -> Void, restore: @escaping @MainActor () -> Void)
        throws
    {
        let mode = self == .otherMode ? RunLoop.Mode("Selection.Private") : .eventTracking
        let name = mode.rawValue as CFString
        let loop = CFRunLoopGetMain()
        var trace = ""
        let first: @MainActor () -> Void = {
            move()
            trace += "A"
        }
        let last: @MainActor () -> Void = {
            restore()
            trace += "B"
        }
        func turn(_ work: (@MainActor () -> Void)...) {
            for action in work {
                CFRunLoopPerformBlock(loop, name) {
                    MainActor.assumeIsolated {
                        #expect(RunLoop.current.currentMode == mode)
                        action()
                    }
                }
            }
            CFRunLoopRunInMode(CFRunLoopMode(name), 0, false)
        }
        switch self {
        case .adjacent:
            first()
            last()
        case .callback:
            turn {
                first()
                last()
            }
        case .siblings: turn(first, last)
        case .entry:
            first()
            turn(last)
        case .exit:
            turn(first)
            last()
        case .separate, .otherMode:
            turn(first)
            turn(last)
        case .nested:
            turn {
                first()
                turn(last)
            }
        }
        try #require(trace == "AB")
    }
}
