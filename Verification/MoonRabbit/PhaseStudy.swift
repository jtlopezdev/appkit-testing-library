// SPDX-FileCopyrightText: 2026 AppKitTesting contributors
// SPDX-License-Identifier: MPL-2.0

import AppKit
import AppKitTesting
import Testing

@testable import MoonRabbit

/// The direct build keeps both selection getters and setters intact.
/// A second build injects the same writer while a getter returns.
@MainActor
@Suite(.serialized)
struct PhaseStudy {
    @Test func scenarios() async throws {
        try await run("direct", schedules: ["bare", "format", "batch", "other"]) { _, _, _, write in
            write()
        }
    }

    typealias Trigger =
        @MainActor (
            PrismTerminalView, String, Bool, @escaping @MainActor () -> Void
        ) -> Void

    func run(_ site: String, schedules: [String], trigger: Trigger) async throws {
        for schedule in schedules {
            for mode in ["witness", "plain", "sampled", "restored"] {
                for (name, target) in [
                    ("idle", "A"), ("same", "A"), ("normalized", "E"), ("caret", "C"),
                    ("caretSide", "I"), ("affinity", "A"), ("wrapped", "B"), ("secondary", "X"),
                ] {
                    try await trial(site, schedule, mode, name, target, trigger)
                }
            }
        }
    }

    private func trial(
        _ site: String, _ schedule: String, _ mode: String, _ name: String, _ target: String,
        _ trigger: Trigger
    ) async throws {
        let fixture = try HostedTerminal(setup: SelectionPage.command)
        let pane = fixture.left
        let view = pane.terminal
        defer {
            view.clipboard.releaseGlobally()
            fixture.close()
        }
        try await fixture.host.waitUntil("terminal backing layer", timeout: .seconds(8)) {
            view.layer != nil
        }
        try await SelectionPage.waitForTail(fixture)
        let page = try SelectionPage(pane)
        let focus = try pane.element.watchFocus { view.fileSession }
        try #require(view.textLayoutManager == nil && view.liveFind == nil)
        let manager = try #require(view.layoutManager)
        let layer = try #require(view.layer)
        let storage = try #require(view.textStorage)
        let delegate = storage.delegate
        let foreign = NSTextStorage(string: "other")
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
        let key = NSAttributedString.Key.underlineStyle
        let mark = NSUnderlineStyle.double.rawValue
        let attribute = storage.attribute(key, at: 0, effectiveRange: nil) as? Int
        try #require(attribute != mark)
        let local = schedule == "format" || schedule == "batch"
        let destination = schedule == "other" ? foreign : storage
        let trace = PhaseTrace()
        let stop = trace.observe(view, storage)
        defer { stop() }
        let sampled = mode == "sampled"
        func deliver() throws {
            try #require(view.textStorage === storage && !layer.needsDisplay())
            let restore: @MainActor () -> Void = {
                if name != "idle" { view.setSelectedRange(home, affinity: initial, stillSelecting: true) }
                trace.events += "B"
            }
            trigger(view, site, sampled) {
                trace.events += "A"
                if schedule == "batch" { storage.beginEditing() }
                if name != "idle" {
                    view.setSelectedRanges(ranges, affinity: side, stillSelecting: true)
                }
                if mode == "witness" {
                    page.check(next, side: name == "normalized" ? initial : side, in: view)
                }
                if local || schedule == "other" {
                    destination.addAttribute(key, value: mark, range: NSRange(location: 0, length: 1))
                }
                if schedule != "hold" { restore() }
                if schedule == "batch" { storage.endEditing() }
            }
            if schedule == "hold" { restore() }
        }
        let result: String
        if sampled {
            let samples = try pane.element.sampleSelection(during: deliver)
            if samples.observedRangeChange || samples.observedAffinityChange {
                try #require(samples.intermediateCount > 0)
            }
            result =
                "range=\(samples.observedRangeChange) side=\(samples.observedAffinityChange)"
                + " skipped=\(samples.skippedGetterHint)"
        } else {
            try deliver()
            result = "off"
        }
        try #require(trace.loops == 0 && trace.notices == 0)
        try #require(view.selectedReferenceWatch == nil && view.textStorage === storage)
        try #require(view.layer === layer && storage.delegate === delegate)
        try #require(view.textLayoutManager == nil && view.layoutManager === manager)
        try #require(
            (storage.attribute(key, at: 0, effectiveRange: nil) as? Int) == (local ? mark : attribute))
        try #require(
            (foreign.attribute(key, at: 0, effectiveRange: nil) as? Int) == (schedule == "other" ? mark : nil)
        )
        try #require(page.identify(view) == start && view.selectionAffinity == initial)
        try page.checkVisibleSelection(start, in: pane)
        try page.verify(in: pane)
        try focus.verify()
        try fixture.host.checkIsolation()
        print("ATL phase \(site) \(schedule) \(mode) \(name) \(result) events=\(trace.events)")
    }
}

@MainActor
private final class PhaseTrace {
    var events = ""
    var loops = 0
    var notices = 0

    func observe(_ view: NSTextView, _ storage: NSTextStorage) -> () -> Void {
        let center = NotificationCenter.default
        let tokens = [
            center.addObserver(forName: NSTextView.didChangeSelectionNotification, object: view, queue: nil) {
                _ in MainActor.assumeIsolated { self.notices += 1 }
            },
            center.addObserver(
                forName: NSTextStorage.willProcessEditingNotification, object: storage, queue: nil
            ) {
                _ in MainActor.assumeIsolated { self.events += "w" }
            },
            center.addObserver(
                forName: NSTextStorage.didProcessEditingNotification, object: storage, queue: nil
            ) {
                _ in MainActor.assumeIsolated { self.events += "d" }
            },
        ]
        let phases = CFRunLoopObserverCreateWithHandler(
            nil, CFRunLoopActivity.allActivities.rawValue, true, 0
        ) { _, _ in MainActor.assumeIsolated { self.loops += 1 } }
        CFRunLoopAddObserver(CFRunLoopGetMain(), phases, .commonModes)
        return {
            CFRunLoopObserverInvalidate(phases)
            for token in tokens { center.removeObserver(token) }
        }
    }
}
