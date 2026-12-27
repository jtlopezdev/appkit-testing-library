// SPDX-FileCopyrightText: 2026 AppKitTesting contributors
// SPDX-License-Identifier: MPL-2.0

import AppKit
import AppKitTesting
import Testing

@MainActor
struct SelectionGetterTests {
    enum Site: CaseIterable { case direct, accessibility, ranges, affinity }
    enum Timing: CaseIterable { case adjacent, format, batch, unrelated, held }
    enum Change: CaseIterable { case caret, caretSide, rangeSide, equal }

    @Test(arguments: Site.allCases, Timing.allCases)
    func singlePhase(site: Site, timing: Timing) throws {
        for change in Change.allCases {
            try exercise(site, timing, change)
        }
    }

    private func exercise(_ site: Site, _ timing: Timing, _ change: Change) throws {
        let view = ReturningEditor(usingTextLayoutManager: false)
        let frame = NSRect(x: 0, y: 0, width: 480, height: 90)
        // Keep the borrowed window and give TextKit a fixed viewport.
        // A resizable editor can size itself to its initial empty document.
        view.isVerticallyResizable = false
        view.frame = frame
        view.string = "a🦊e\u{301}界x🦊"
        view.isEditable = false
        view.wantsLayer = true
        let window = NSWindow(contentRect: frame, styleMask: .titled, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        window.contentView?.addSubview(view)
        let host = try AppKitHost(window: window)
        defer { host.close() }
        let item = try host.byRole(.textArea).exactlyOne()
        try #require(window.makeFirstResponder(view))
        let storage = try #require(view.textStorage)
        let unrelated = NSTextStorage(string: "xyz")
        let layer = try #require(view.layer)
        let home = NSRange(location: 1, length: change == .rangeSide ? 2 : 0)
        let other = change == .caret ? NSRange(location: 7, length: 0) : home
        let flip = change == .caretSide || change == .rangeSide
        let side: NSSelectionAffinity = flip ? .upstream : .downstream
        view.setSelectedRange(home, affinity: .downstream, stillSelecting: false)
        try #require(view.visibleRect.contains(frame))
        _ = try item.sampleDrawing()
        let original = try item.textSelection
        var writes = ""
        let restore: @MainActor () -> Void = {
            view.setSelectedRange(home, affinity: .downstream, stillSelecting: true)
            writes += "B"
        }
        let write: @MainActor () -> Void = {
            if timing == .batch { storage.beginEditing() }
            view.setSelectedRange(other, affinity: side, stillSelecting: true)
            #expect(view.selectedRange() == other && view.currentSide == side)
            writes += "A"
            if timing == .format || timing == .batch || timing == .unrelated {
                let target = timing == .unrelated ? unrelated : storage
                target.addAttribute(.underlineStyle, value: 9, range: NSRange(location: 0, length: 1))
            }
            if timing != .held { restore() }
            if timing == .batch { storage.endEditing() }
        }
        let samples = try item.sampleSelection {
            switch site {
            case .direct: write()
            case .accessibility:
                view.inAccessibility = write
                _ = view.accessibilitySelectedTextRange()
            case .ranges, .affinity:
                if site == .ranges { view.inRanges = write } else { view.inAffinity = write }
                view.needsLayout = true
            }
            if timing == .held { restore() }
        }
        try #require(writes == "AB")
        let nested = site == .ranges || site == .affinity
        let exposed = nested ? timing == .held : timing == .format
        #expect(samples.observedRangeChange == (exposed && change == .caret))
        #expect(samples.observedAffinityChange == (exposed && flip))
        #expect(samples.skippedGetterHint == (nested && (timing == .format || timing == .batch)))
        #expect(view.nestedAccessChecks == 0)
        #expect(view.textStorage === storage && view.layer === layer && view.textLayoutManager == nil)
        #expect(try item.textSelection == original)
        try host.checkIsolation()
    }

    @Test(arguments: [false, true], [false, true])
    func unstableEndpoint(after: Bool, affinity: Bool) throws {
        let view = ReturningEditor(usingTextLayoutManager: false)
        let host = try AppKitHost(view)
        defer { host.close() }
        view.string = "red red"
        let item = try host.byRole(.textArea).exactlyOne()
        try item.focus()
        let first = NSRange(location: 0, length: 3)
        let other = affinity ? first : NSRange(location: 4, length: 3)
        let side: NSSelectionAffinity = affinity ? .upstream : .downstream
        view.setSelectedRange(first, affinity: .downstream, stillSelecting: false)
        var writes = 0
        var deliveries = 0
        func arm() {
            let change: @MainActor () -> Void = {
                writes += 1
                view.setSelectedRange(other, affinity: side, stillSelecting: true)
            }
            if affinity { view.inAffinity = change } else { view.inRanges = change }
        }
        if !after { arm() }
        expectFailure(.stale) {
            _ = try item.sampleSelection {
                deliveries += 1
                if after { arm() }
            }
        }
        #expect(writes == 1 && deliveries == (after ? 1 : 0))
        #expect(view.selectedRange() == other && view.currentSide == side)
        let fresh = try item.sampleSelection {}
        #expect(!fresh.observedRangeChange && !fresh.observedAffinityChange)
        try host.checkIsolation()
    }

    @Test(arguments: [false, true])
    func editingDoesNotAuthorizeReadingARestrictedSelection(textKit2: Bool) throws {
        let view = ReturningEditor(usingTextLayoutManager: textKit2)
        view.string = "private message"
        let host = try AppKitHost(view)
        defer { host.close() }
        let item = try host.byRole(.textArea).exactlyOne()
        try item.focus()
        let storage = try #require(view.textStorage)
        var calls = 0
        let error = expectFailure(.unsupported) {
            _ = try item.sampleSelection {
                calls += 1
                view.denied = true
                defer { view.denied = false }
                storage.addAttribute(.underlineStyle, value: 1, range: NSRange(location: 0, length: 1))
            }
        }
        #expect(calls == 1 && view.deniedReads == 0 && !error.contains("private message"))
        let next = try item.sampleSelection {
            storage.removeAttribute(.underlineStyle, range: NSRange(location: 0, length: 1))
        }
        #expect(next.intermediateCount > 0 && !next.observedRangeChange && !next.observedAffinityChange)
        #expect((view.textLayoutManager != nil) == textKit2)
        try host.checkIsolation()
    }

    @Test func replacingStorageInTheLastGetterInvalidatesTheObservation() throws {
        let view = ReturningEditor(usingTextLayoutManager: false)
        view.string = "red red"
        let host = try AppKitHost(view)
        defer { host.close() }
        let item = try host.byRole(.textArea).exactlyOne()
        try item.focus()
        let storage = try #require(view.textStorage)
        let replacement = NSTextStorage(attributedString: storage)
        let manager = try #require(view.layoutManager)
        var calls = 0
        expectFailure(.stale) {
            _ = try item.sampleSelection {
                calls += 1
                view.inRanges = { manager.replaceTextStorage(replacement) }
            }
        }
        #expect(calls == 1 && view.textStorage === replacement)
        let next = try item.sampleSelection {
            storage.addAttribute(.underlineStyle, value: 1, range: NSRange(location: 0, length: 1))
        }
        #expect(next.intermediateCount == 0)
        try host.checkIsolation()
    }

    @Test(arguments: [false, true])
    func nestedScopesCannotEnterEachOthersNativeGetters(borrowed: Bool) throws {
        let view = ReturningEditor(usingTextLayoutManager: false)
        view.string = "real text"
        let window =
            borrowed
            ? NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 480, height: 90),
                styleMask: .titled, backing: .buffered, defer: false) : nil
        window?.isReleasedWhenClosed = false
        window?.contentView = view
        defer { window?.close() }
        let host: AppKitHost
        if let window { host = try AppKitHost(window: window) } else { host = try AppKitHost(view) }
        defer { host.close() }
        let item = try host.byRole(.textArea).exactlyOne()
        try item.focus()
        var edits = 0
        let outer = try item.sampleSelection {
            let inner = try item.sampleSelection {
                view.inRanges = {
                    edits += 1
                    view.textStorage?.addAttribute(
                        .underlineStyle, value: 1, range: NSRange(location: 0, length: 1))
                    view.window?.viewsNeedDisplay = true
                }
                view.needsLayout = true
            }
            #expect(inner.skippedGetterHint && !inner.observedRangeChange && !inner.observedAffinityChange)
        }
        #expect(outer.skippedGetterHint && !outer.observedRangeChange && !outer.observedAffinityChange)
        #expect(edits == 1)
        #expect(view.nestedAccessChecks == 0)
        try host.checkIsolation()
    }

    @Test func startingAnotherSampleFromTheGetterCannotDeliverItsOperation() throws {
        let view = ReturningEditor(usingTextLayoutManager: false)
        let host = try AppKitHost(view)
        defer { host.close() }
        let item = try host.byRole(.textArea).exactlyOne()
        try item.focus()
        var calls = 0
        var attempts = 0
        let outer = try item.sampleSelection {
            view.inRanges = {
                attempts += 1
                expectFailure(.unsupported) {
                    _ = try item.sampleSelection { calls += 1 }
                }
            }
            view.needsLayout = true
        }
        #expect(attempts == 1 && calls == 0)
        #expect(!outer.observedRangeChange && !outer.observedAffinityChange)
        _ = try item.sampleSelection { calls += 1 }
        #expect(calls == 1)
        try host.checkIsolation()
    }

    @Test func aGetterRequestingItsOwnLayoutDoesNotReceiveAnExtraRead() throws {
        let view = ReturningEditor(usingTextLayoutManager: false)
        let host = try AppKitHost(view)
        defer { host.close() }
        let item = try host.byRole(.textArea).exactlyOne()
        try item.focus()
        var reads = 0
        func schedule() {
            view.inRanges = {
                reads += 1
                if reads < 4 { schedule() }
                view.needsLayout = true
            }
        }
        let result = try item.sampleSelection {
            schedule()
            view.needsLayout = true
            view.inRanges = nil
        }
        #expect(reads == 1 && view.nestedAccessChecks == 0)
        #expect(result.skippedGetterHint && result.intermediateCount == 1)
        #expect(!result.observedRangeChange && !result.observedAffinityChange)
        let fresh = try item.sampleSelection {}
        #expect(!fresh.skippedGetterHint && fresh.intermediateCount == 0)
        try host.checkIsolation()
    }

    @Test(arguments: [false, true])
    func aRealReplacementSurvivesStorageCallbacks(textKit2: Bool) throws {
        let view = NSTextView(usingTextLayoutManager: textKit2)
        view.string = "a🦊b"
        let host = try AppKitHost(view)
        defer { host.close() }
        let item = try host.byRole(.textArea).exactlyOne()
        try item.focus()
        let storage = try #require(view.textStorage)
        let delegate = storage.delegate
        view.setSelectedRange(NSRange(location: 1, length: 2))
        let samples = try item.sampleSelection { try host.typePrintableASCII("x") }
        #expect(samples.observedRangeChange && samples.intermediateCount > 0)
        #expect(view.string == "axb" && view.selectedRange() == NSRange(location: 2, length: 0))
        #expect(try item.textSelection.range == NSRange(location: 2, length: 0))
        #expect(view.textStorage === storage && storage.delegate === delegate)
        #expect((view.textLayoutManager != nil) == textKit2)
        try host.checkIsolation()
    }
}

private final class ReturningEditor: NSTextView {
    var inRanges: (() -> Void)?
    var inAffinity: (() -> Void)?
    var inAccessibility: (() -> Void)?
    var currentSide: NSSelectionAffinity { super.selectionAffinity }
    private var reading = false
    var nestedAccessChecks = 0
    var denied = false
    var deniedReads = 0

    // AppKit itself reads affinity while updating a caret. A new sampler
    // read would also need to ask the editor for selection access.
    override func isAccessibilitySelectorAllowed(_ selector: Selector) -> Bool {
        if selector == #selector(NSAccessibilityProtocol.accessibilitySelectedTextRange) {
            if denied { return false }
            if reading { nestedAccessChecks += 1 }
        }
        return super.isAccessibilitySelectorAllowed(selector)
    }

    private func run(_ action: (() -> Void)?) {
        guard let action else { return }
        reading = true
        defer { reading = false }
        action()
    }

    override var selectedRanges: [NSValue] {
        get {
            if denied { deniedReads += 1 }
            let result = super.selectedRanges
            let action = inRanges
            inRanges = nil
            run(action)
            return result
        }
        set { super.selectedRanges = newValue }
    }

    override var selectionAffinity: NSSelectionAffinity {
        let result = super.selectionAffinity
        let action = inAffinity
        inAffinity = nil
        run(action)
        return result
    }

    override func accessibilitySelectedTextRange() -> NSRange {
        let result = super.accessibilitySelectedTextRange()
        let action = inAccessibility
        inAccessibility = nil
        action?()
        return result
    }
}
