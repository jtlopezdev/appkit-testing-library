// SPDX-FileCopyrightText: 2026 AppKitTesting contributors
// SPDX-License-Identifier: MPL-2.0

import AppKit
import AppKitTesting
import Testing

@testable import MoonRabbit

/// Challenge both halves of a paired read, the primary check and a
/// deferred sample. The callback only injects the fault.
@MainActor
@Suite(.serialized)
struct EndpointStudy {
    @Test func scenarios() async throws {
        for phase in ["before", "during", "after"] {
            for timing in ["1", "2", "primary", "redraw", "deferred"] {
                for (name, target) in [
                    ("idle", "A"), ("same", "A"), ("normalized", "E"), ("caret", "C"),
                    ("caretSide", "I"), ("affinity", "A"), ("wrapped", "B"), ("secondary", "X"),
                ] {
                    try await trial(phase, timing, name, target)
                }
            }
        }
    }

    private func trial(_ phase: String, _ timing: String, _ name: String, _ target: String) async throws {
        let fixture = try HostedTerminal(setup: SelectionPage.command)
        let pane = fixture.left
        let view = pane.terminal
        defer {
            view.studyGetter = nil
            view.clipboard.releaseGlobally()
            fixture.close()
        }
        try await fixture.host.waitUntil("terminal backing layer", timeout: .seconds(8)) {
            view.layer != nil
        }
        try await SelectionPage.waitForTail(fixture)
        let page = try SelectionPage(pane)
        let focus = try pane.element.watchFocus { view.fileSession }
        let storage = try #require(view.textStorage)
        let layer = try #require(view.layer)
        try #require(view.textLayoutManager == nil && view.liveFind == nil)
        let manager = try #require(view.layoutManager)
        let caret = name.hasPrefix("caret") || name == "normalized"
        let start = name == "caretSide" ? "I" : caret ? "E" : "A"
        let initial: NSSelectionAffinity = caret ? .downstream : .upstream
        let first = try page.span(start)
        let next = try page.proposal(target, from: first)
        let side: NSSelectionAffinity =
            name == "affinity"
            ? .downstream : name == "caretSide" || name == "normalized" ? .upstream : initial
        let ranges = next.native.map { NSValue(range: $0) }
        let home = first.native[0]
        view.setSelectedRange(home, affinity: initial, stillSelecting: false)
        _ = try pane.element.sampleDrawing()
        try #require(page.identify(view) == start && view.selectionAffinity == initial)
        try #require(
            view.selectedReferenceWatch == nil && manager.firstUnlaidCharacterIndex() == storage.length)
        var notifications = 0
        let notice: @MainActor @Sendable () -> Void = { notifications += 1 }
        let center = NotificationCenter.default
        let token = center.addObserver(
            forName: NSTextView.didChangeSelectionNotification, object: view, queue: nil
        ) { _ in MainActor.assumeIsolated { notice() } }
        defer { center.removeObserver(token) }
        let property = ["normalized", "caretSide", "affinity"].contains(name) ? "affinity" : "ranges"
        let site = timing == "primary" ? "primary" : property
        let ordinal = timing == "1" || timing == "primary" ? 1 : timing == "deferred" ? 3 : 2
        let rect = view.bounds
        var reads = 0
        var path = [String]()
        var trace = ""
        func arm() {
            view.studyGetter = { key in
                path.append(key)
                guard key == site else { return }
                reads += 1
                // An unrelated redraw also occurs in the unchanged controls.
                // Request it in the second getter to challenge the next answer.
                if timing == "deferred" && reads == 2 {
                    trace += "R"
                    layer.setNeedsDisplay(rect)
                }
                guard reads == ordinal else { return }
                view.studyGetter = nil
                trace += "A"
                if name != "idle" {
                    view.setSelectedRanges(ranges, affinity: side, stillSelecting: true)
                }
                if timing == "redraw" {
                    trace += "R"
                    layer.setNeedsDisplay(rect)
                }
            }
        }
        if phase == "before" { arm() }
        let result: String
        do {
            let samples = try pane.element.sampleSelection {
                trace += "C"
                if phase != "before" { arm() }
                if phase == "during" {
                    view.needsLayout = true
                    try #require(view.studyGetter == nil)
                    page.check(next, side: name == "normalized" ? initial : side, in: view)
                    if name != "idle" {
                        view.setSelectedRange(home, affinity: initial, stillSelecting: true)
                    }
                    trace += "B"
                }
            }
            if phase == "during" { try #require(samples.intermediateCount > 0) }
            result =
                "range=\(samples.observedRangeChange) side=\(samples.observedAffinityChange)"
                + " skipped=\(samples.skippedGetterHint)"
        } catch let error as AppKitTestError where error.reason == .stale {
            result = "stale"
        }
        // A matching ordinal in an incidental getter during setup would
        // test the wrong fault. Check the entire order up to the write.
        let pair = ["ranges", "affinity"]
        let prefix =
            timing == "primary" ? pair + pair : Array(repeating: pair, count: ordinal - 1).flatMap { $0 }
        try #require(path == prefix + (site == "affinity" ? pair : [site]))
        try #require(view.studyGetter == nil && reads == ordinal && notifications == 0)
        if phase == "during" {
            page.check(first, side: initial, in: view)
        } else {
            page.check(next, side: name == "normalized" ? initial : side, in: view)
        }
        try #require(view.selectedReferenceWatch == nil && view.textStorage === storage)
        try #require(view.layer === layer && view.textLayoutManager == nil && view.layoutManager === manager)
        try page.verify(in: pane)
        try focus.verify()
        try fixture.host.checkIsolation()
        print("ATL endpoint \(phase) \(timing) \(site) \(name) \(result) trace=\(trace)")
    }
}
