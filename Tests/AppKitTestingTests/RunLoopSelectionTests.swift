// SPDX-FileCopyrightText: 2026 AppKitTesting contributors
// SPDX-License-Identifier: MPL-2.0

import AppKit
import AppKitTesting
import Testing

@MainActor
struct RunLoopSelectionTests {
    enum Schedule: CaseIterable {
        case adjacent, oneCallback, sameBatch, entry, exit, separate, nested, privateMode
    }

    enum Change: CaseIterable {
        case caret, caretSide, rangeSide, unchanged
    }

    @Test(arguments: Schedule.allCases, Change.allCases)
    func borrowedWindow(schedule: Schedule, change: Change) throws {
        let frame = NSRect(x: 0, y: 0, width: 500, height: 120)
        let view = NSTextView(usingTextLayoutManager: false)
        view.frame = frame
        view.isEditable = false
        view.isSelectable = true
        view.wantsLayer = true
        view.string = "a🦊e\u{301}界x🦊"
        let window = NSWindow(contentRect: frame, styleMask: .titled, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        window.contentView = view
        let host = try AppKitHost(window: window)
        defer { host.close() }
        let item = try host.byRole(.textArea).exactlyOne()
        try #require(window.makeFirstResponder(view))
        let layer = try #require(view.layer)
        let home = NSRange(location: 1, length: change == .rangeSide ? 2 : 0)
        let other = change == .caret ? NSRange(location: 7, length: 0) : home
        let flip = change == .caretSide || change == .rangeSide
        let side: NSSelectionAffinity = flip ? .upstream : .downstream
        view.setSelectedRange(home, affinity: .downstream, stillSelecting: false)
        let original = try item.textSelection
        let mode = schedule == .privateMode ? RunLoop.Mode("Selection.Private") : .eventTracking
        var trace = ""
        let move: @MainActor () -> Void = {
            view.setSelectedRange(other, affinity: side, stillSelecting: true)
            #expect(view.selectedRange() == other && view.selectionAffinity == side)
            trace += "A"
        }
        let restore: @MainActor () -> Void = {
            view.setSelectedRange(home, affinity: .downstream, stillSelecting: true)
            trace += "B"
        }
        let samples = try item.sampleSelection {
            switch schedule {
            case .adjacent:
                move()
                restore()
            case .oneCallback:
                turn(mode) {
                    move()
                    restore()
                }
            case .sameBatch: turn(mode, move, restore)
            case .entry:
                move()
                turn(mode, restore)
            case .exit:
                turn(mode, move)
                restore()
            case .separate, .privateMode:
                turn(mode, move)
                turn(mode, restore)
            case .nested:
                turn(mode) {
                    move()
                    turn(mode, restore)
                }
            }
        }
        try #require(trace == "AB")
        let exposed = [.entry, .exit, .separate, .nested].contains(schedule)
        if exposed { #expect(samples.intermediateCount > 0) }
        #expect(samples.observedRangeChange == (exposed && change == .caret))
        #expect(samples.observedAffinityChange == (exposed && flip))
        #expect(view.layer === layer && window.firstResponder === view)
        #expect(try item.textSelection == original)
        try host.checkIsolation()
    }

    @Test func samplingNeverRunsPendingWork() throws {
        let view = NSTextView(usingTextLayoutManager: false)
        let host = try AppKitHost(view)
        defer { host.close() }
        let item = try host.byRole(.textArea).exactlyOne()
        try item.focus()
        var trace = ""
        let append: @MainActor () -> Void = { trace += "B" }
        CFRunLoopPerformBlock(CFRunLoopGetMain(), RunLoop.Mode.eventTracking.rawValue as CFString) {
            MainActor.assumeIsolated { append() }
        }
        let samples = try item.sampleSelection { trace += "A" }
        #expect(trace == "A")
        #expect(!samples.observedRangeChange && !samples.observedAffinityChange)
        turn(.eventTracking) { trace += "C" }
        #expect(trace == "ABC")
        try host.checkIsolation()
    }

    @Test func aChangeBetweenPhasesCanEndBeforeLoopExit() throws {
        let view = NSTextView(usingTextLayoutManager: false)
        view.string = "red red"
        let host = try AppKitHost(view)
        defer { host.close() }
        let item = try host.byRole(.textArea).exactlyOne()
        try item.focus()
        let home = NSRange(location: 0, length: 3)
        view.setSelectedRange(home, affinity: .downstream, stillSelecting: false)
        let mode = CFRunLoopMode(RunLoop.Mode.eventTracking.rawValue as CFString)
        var trace = ""
        // Change only affinity. The entry and exit selections are identical.
        let change: @MainActor (NSSelectionAffinity) -> Void = { side in
            view.setSelectedRange(home, affinity: side, stillSelecting: true)
            #expect(view.selectionAffinity == side)
            trace += side == .upstream ? "A" : "B"
        }
        let beforeTimers = try #require(
            CFRunLoopObserverCreateWithHandler(nil, CFRunLoopActivity.beforeTimers.rawValue, false, 10) {
                _, _ in
                MainActor.assumeIsolated { change(.upstream) }
            })
        let beforeSources = try #require(
            CFRunLoopObserverCreateWithHandler(nil, CFRunLoopActivity.beforeSources.rawValue, false, 10) {
                _, _ in
                MainActor.assumeIsolated { change(.downstream) }
            })
        CFRunLoopAddObserver(CFRunLoopGetMain(), beforeTimers, mode)
        CFRunLoopAddObserver(CFRunLoopGetMain(), beforeSources, mode)
        defer {
            CFRunLoopObserverInvalidate(beforeSources)
            CFRunLoopObserverInvalidate(beforeTimers)
        }
        let samples = try item.sampleSelection {
            turn(.eventTracking) { trace += "C" }
        }
        #expect(trace == "ABC")
        #expect(samples.observedAffinityChange && !samples.observedRangeChange)
        #expect(view.selectedRange() == home && view.selectionAffinity == .downstream)
        try host.checkIsolation()
    }

    @Test func deniedBeforeSamplingDoesNotEnterAnIdentityGetter() throws {
        let view = LoopEditor(usingTextLayoutManager: false)
        let host = try AppKitHost(view)
        defer { host.close() }
        let item = try host.byRole(.textArea).exactlyOne()
        try item.focus()
        var calls = 0
        view.denied = true
        expectFailure(.unsupported) {
            _ = try item.sampleSelection { calls += 1 }
        }
        view.denied = false
        #expect(calls == 0 && view.denials > 0)
        #expect(view.deniedReads == 0)
        try host.checkIsolation()
    }

    @Test func accessLostOnlyAtLoopEntry() throws {
        let view = LoopEditor(usingTextLayoutManager: false)
        view.string = "private message"
        let host = try AppKitHost(view)
        defer { host.close() }
        let item = try host.byRole(.textArea).exactlyOne()
        try item.focus()
        // Deny exactly across the entry sample at order zero. Other AppKit
        // work in the turn can read the editor independently of this test.
        var trace = ""
        let setAccess: @MainActor (Bool) -> Void = { denied in
            view.denied = denied
            trace += denied ? "A" : "B"
        }
        let mode = CFRunLoopMode(RunLoop.Mode.eventTracking.rawValue as CFString)
        let deny = try #require(
            CFRunLoopObserverCreateWithHandler(nil, CFRunLoopActivity.entry.rawValue, false, -1) { _, _ in
                MainActor.assumeIsolated { setAccess(true) }
            })
        let restore = try #require(
            CFRunLoopObserverCreateWithHandler(nil, CFRunLoopActivity.entry.rawValue, false, 1) { _, _ in
                MainActor.assumeIsolated { setAccess(false) }
            })
        CFRunLoopAddObserver(CFRunLoopGetMain(), deny, mode)
        CFRunLoopAddObserver(CFRunLoopGetMain(), restore, mode)
        defer {
            CFRunLoopObserverInvalidate(deny)
            CFRunLoopObserverInvalidate(restore)
        }
        var calls = 0
        let error = expectFailure(.unsupported) {
            _ = try item.sampleSelection {
                calls += 1
                turn(.eventTracking) { trace += "C" }
            }
        }
        #expect(!error.contains("private message"))
        #expect(trace == "ABC" && calls == 1 && !view.denied)
        #expect(view.denials > 0 && view.deniedReads == 0)
        let next = try item.sampleSelection { turn(.eventTracking) {} }
        #expect(next.intermediateCount > 0 && !next.observedRangeChange && !next.observedAffinityChange)
        try host.checkIsolation()
    }

    @Test func throwingInnerSamplerLeavesTheOuterObserverActive() throws {
        enum Stop: Error { case requested }
        let view = LoopEditor(usingTextLayoutManager: false)
        view.string = "red red"
        let host = try AppKitHost(view)
        defer { host.close() }
        let item = try host.byRole(.textArea).exactlyOne()
        try item.focus()
        let first = NSRange(location: 0, length: 3)
        view.setSelectedRange(first, affinity: .downstream, stillSelecting: false)
        var trace = ""
        let outer = try item.sampleSelection {
            #expect(throws: Stop.requested) {
                _ = try item.sampleSelection {
                    turn(.eventTracking) { trace += "A" }
                    throw Stop.requested
                }
            }
            view.setSelectedRange(first, affinity: .upstream, stillSelecting: true)
            turn(.eventTracking) {
                trace += "B"
                view.setSelectedRange(first, affinity: .downstream, stillSelecting: true)
            }
        }
        #expect(trace == "AB")
        #expect(outer.observedAffinityChange && !outer.observedRangeChange)
        let checks = view.checks
        turn(.eventTracking) { trace += "C" }
        #expect(view.checks == checks && trace == "ABC")
        try host.checkIsolation()
    }

    @Test func aSamplingGetterCanConsumeTheQueuedRestore() throws {
        let view = LoopEditor(usingTextLayoutManager: false)
        view.string = "red red"
        let host = try AppKitHost(view)
        defer { host.close() }
        let item = try host.byRole(.textArea).exactlyOne()
        try item.focus()
        let first = NSRange(location: 0, length: 3)
        view.setSelectedRange(first, affinity: .downstream, stillSelecting: false)
        var trace = ""
        expectFailure(.unsupported) {
            _ = try item.sampleSelection {
                view.setSelectedRange(first, affinity: .upstream, stillSelecting: true)
                view.onRead = {
                    trace += "read "
                    turn(.eventTracking) { trace += "inner " }
                    trace += "return"
                }
                turn(.eventTracking) {
                    trace += "restore "
                    view.setSelectedRange(first, affinity: .downstream, stillSelecting: true)
                }
            }
        }
        #expect(trace == "read restore inner return")
        #expect(view.selectedRange() == first && view.selectionAffinity == .downstream)
        try host.checkIsolation()
    }

    @Test(arguments: [false, true])
    func endpointsMustNotRunASecondLoop(after: Bool) throws {
        let view = LoopEditor(usingTextLayoutManager: false)
        let host = try AppKitHost(view)
        defer { host.close() }
        let item = try host.byRole(.textArea).exactlyOne()
        try item.focus()
        var calls = 0
        var entries = 0
        let enter = { turn(.eventTracking) { entries += 1 } }
        if !after { view.onRead = enter }
        expectFailure(.unsupported) {
            _ = try item.sampleSelection {
                calls += 1
                if after { view.onRead = enter }
            }
        }
        #expect(calls == (after ? 1 : 0) && entries == 1)
        let next = try item.sampleSelection {}
        #expect(!next.observedRangeChange && !next.observedAffinityChange)
        try host.checkIsolation()
    }

    // Only the writer enters the loop. No key or pointer events are sent.
    private func turn(_ mode: RunLoop.Mode, _ work: (@MainActor () -> Void)...) {
        let name = mode.rawValue as CFString
        for action in work {
            CFRunLoopPerformBlock(CFRunLoopGetMain(), name) {
                MainActor.assumeIsolated { action() }
            }
        }
        CFRunLoopRunInMode(CFRunLoopMode(name), 0, false)
    }
}

private final class LoopEditor: NSTextView {
    var checks = 0
    var denied = false
    var denials = 0
    var deniedReads = 0
    var onRead: (() -> Void)?

    // An accessibility identity probe can itself consult native selection.
    // This makes that indirect read deterministic even on newer AppKit.
    override func isAccessibilityElement() -> Bool {
        if denied { _ = selectedRanges }
        return super.isAccessibilityElement()
    }

    override func isAccessibilitySelectorAllowed(_ selector: Selector) -> Bool {
        if selector == #selector(NSAccessibilityProtocol.accessibilitySelectedTextRange) {
            checks += 1
            if denied {
                denials += 1
                return false
            }
        }
        return super.isAccessibilitySelectorAllowed(selector)
    }

    override var selectedRanges: [NSValue] {
        get {
            if denied { deniedReads += 1 }
            let action = onRead
            onRead = nil
            action?()
            return super.selectedRanges
        }
        set { super.selectedRanges = newValue }
    }
}
