// SPDX-FileCopyrightText: 2026 AppKitTesting contributors
// SPDX-License-Identifier: MPL-2.0

import AppKit
import AppKitTesting
import Testing

@MainActor
struct SelectionLastReturnTests {
    enum Stage: CaseIterable { case before, during, after }
    enum Fault: CaseIterable { case caret, wrapped, secondary, side, redraw, equal }

    @Test(arguments: [false, true], [false, true])
    func ordinarySelectionsRemainIntact(textKit2: Bool, marked: Bool) throws {
        let editor = NSTextView(usingTextLayoutManager: textKit2)
        editor.isRichText = false
        editor.string = "a🦊e\u{301}界x🦊"
        let host = try AppKitHost(editor)
        defer { host.close() }
        let item = try host.byRole(.textArea).exactlyOne()
        try item.focus()
        let first = NSRange(location: 1, length: 2)
        let ranges = marked ? [NSRange(location: 2, length: 2)] : [first, NSRange(location: 7, length: 2)]
        if marked {
            editor.setMarkedText(
                "kana", selectedRange: NSRange(location: 1, length: 2), replacementRange: first)
        } else {
            editor.selectedRanges = ranges.map { NSValue(range: $0) }
        }
        try #require(editor.hasMarkedText() == marked && editor.selectedRanges.map(\.rangeValue) == ranges)
        let side = editor.selectionAffinity
        let samples = try item.sampleSelection { editor.needsLayout = true }
        #expect(
            samples.intermediateCount > 0 && !samples.observedRangeChange && !samples.observedAffinityChange)
        #expect(editor.selectedRanges.map(\.rangeValue) == ranges && editor.selectionAffinity == side)
        #expect((editor.textLayoutManager != nil) == textKit2)
        #expect(editor.hasMarkedText() == marked)
        if marked {
            #expect(editor.markedRange() == NSRange(location: 1, length: 4))
            try host.insertText("仮名")
            #expect(!editor.hasMarkedText() && editor.string.utf16.elementsEqual("a仮名e\u{301}界x🦊".utf16))
        }
        try host.checkIsolation()
    }

    @Test(arguments: Stage.allCases, Fault.allCases)
    func lastAnswer(stage: Stage, fault: Fault) throws {
        let editor = LastReturnEditor(usingTextLayoutManager: false)
        let frame = NSRect(x: 0, y: 0, width: 480, height: 90)
        editor.isVerticallyResizable = false
        editor.frame = frame
        editor.string = "a🦊e\u{301}界x🦊"
        editor.isEditable = false
        editor.wantsLayer = true
        let window = NSWindow(contentRect: frame, styleMask: .titled, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        window.contentView?.addSubview(editor)
        let host = try AppKitHost(window: window)
        defer { host.close() }
        let item = try host.byRole(.textArea).exactlyOne()
        try #require(window.makeFirstResponder(editor))
        let layer = try #require(editor.layer)
        let first = NSValue(range: NSRange(location: 1, length: fault == .caret ? 0 : 2))
        let next = NSValue(range: NSRange(location: 7, length: first.rangeValue.length))
        let changed = fault == .caret || fault == .wrapped || fault == .secondary
        let ranges = fault == .secondary ? [first, next] : changed ? [next] : [first]
        let side: NSSelectionAffinity = fault == .side ? .upstream : .downstream
        editor.setSelectedRanges([first], affinity: .downstream, stillSelecting: false)
        try #require(editor.visibleRect.contains(frame))
        _ = try item.sampleDrawing()
        var writes = 0
        func arm() {
            let change: @MainActor () -> Void = {
                writes += 1
                if fault == .redraw {
                    layer.setNeedsDisplay(frame)
                } else {
                    editor.setSelectedRanges(ranges, affinity: side, stillSelecting: true)
                }
            }
            if fault == .side {
                editor.onSide = { editor.onSide = change }
            } else {
                editor.onList = { editor.onList = change }
            }
        }
        var calls = 0
        if stage == .before { arm() }
        func sample() throws -> Element.SelectionSamples {
            try item.sampleSelection {
                calls += 1
                if stage != .before { arm() }
                if stage == .during {
                    editor.needsLayout = true
                    try #require(writes == 1)
                    try #require(editor.selectedRanges == ranges && editor.selectionAffinity == side)
                    editor.setSelectedRanges([first], affinity: .downstream, stillSelecting: true)
                }
            }
        }
        if changed && stage != .during {
            expectFailure(.stale) { _ = try sample() }
            #expect(calls == (stage == .before ? 0 : 1))
        } else {
            let result = try sample()
            #expect(calls == 1)
            #expect(result.observedRangeChange == changed)
            // No independent native read of affinity. A change before delivery
            // can first become visible at the end of the operation.
            #expect(result.observedAffinityChange == (fault == .side && stage == .before))
            if fault == .redraw { #expect(result.skippedGetterHint) }
        }
        #expect(writes == 1)
        #expect(editor.selectedRanges == (stage == .during ? [first] : ranges))
        #expect(editor.selectionAffinity == (stage == .during ? .downstream : side))
        #expect(editor.layer === layer && editor.textLayoutManager == nil)
        try host.checkIsolation()
    }

    @Test(arguments: [false, true])
    func contradictoryPrimaryCannotEstablishMovement(during: Bool) throws {
        let editor = LastReturnEditor(usingTextLayoutManager: false)
        editor.string = "red red"
        let host = try AppKitHost(editor)
        defer { host.close() }
        let item = try host.byRole(.textArea).exactlyOne()
        try item.focus()
        editor.setSelectedRange(NSRange(location: 0, length: 3))
        var calls = 0
        if !during { editor.contradict = true }
        expectFailure(.stale) {
            _ = try item.sampleSelection {
                calls += 1
                editor.contradict = true
                editor.needsLayout = true
                editor.contradict = false
            }
        }
        editor.contradict = false
        #expect(calls == (during ? 1 : 0))
        #expect(editor.selectedRange() == NSRange(location: 0, length: 3))
        let next = try item.sampleSelection {}
        #expect(!next.observedRangeChange && !next.observedAffinityChange)
        try host.checkIsolation()
    }

    @Test(arguments: [false, true])
    func permissionLossAroundPrimaryRead(withdrawInside: Bool) throws {
        let editor = LastReturnEditor(usingTextLayoutManager: false)
        editor.string = "private"
        let host = try AppKitHost(editor)
        defer { host.close() }
        let item = try host.byRole(.textArea).exactlyOne()
        try item.focus()
        var calls = 0
        var faults = 0
        expectFailure(.unsupported) {
            _ = try item.sampleSelection {
                calls += 1
                let withdraw: @MainActor () -> Void = {
                    faults += 1
                    editor.denied = true
                }
                if withdrawInside {
                    editor.onPrimary = withdraw
                } else {
                    editor.onSide = { editor.onSide = withdraw }
                }
                defer { editor.denied = false }
                editor.needsLayout = true
            }
        }
        #expect(calls == 1 && faults == 1 && editor.restrictedReads == 0)
        try host.checkIsolation()
    }

    @Test func losingFocusWhileCheckingThePrimaryPreventsDelivery() throws {
        let editor = LastReturnEditor(usingTextLayoutManager: false)
        editor.string = "red red"
        let host = try AppKitHost(editor)
        defer { host.close() }
        let item = try host.byRole(.textArea).exactlyOne()
        try item.focus()
        var calls = 0
        var resigned = false
        editor.onPrimary = { resigned = editor.window?.makeFirstResponder(nil) == true }
        expectFailure(.noFocus) {
            _ = try item.sampleSelection { calls += 1 }
        }
        #expect(resigned && calls == 0)
        try host.checkIsolation()
    }

    @Test func aSecondMatchDuringThePrimaryCheckPreventsDelivery() throws {
        let panel = NSView()
        let editor = LastReturnEditor(frame: NSRect(x: 8, y: 8, width: 200, height: 40))
        editor.setAccessibilityLabel("Message")
        panel.addSubview(editor)
        let host = try AppKitHost(panel)
        defer { host.close() }
        let field = host.byRole(.textArea, name: "Message")
        let item = try field.exactlyOne()
        try item.focus()
        let other = NSTextView(frame: NSRect(x: 8, y: 64, width: 200, height: 40))
        other.setAccessibilityLabel("Message")
        editor.onPrimary = { panel.addSubview(other) }
        var calls = 0
        expectFailure(.ambiguous) {
            _ = try item.sampleSelection { calls += 1 }
        }
        #expect(calls == 0)
        expectFailure(.ambiguous) { _ = try field.exactlyOne() }
        other.removeFromSuperview()
        _ = try item.sampleSelection { calls += 1 }
        #expect(calls == 1)
        try host.checkIsolation()
    }

    @Test(arguments: [false, true])
    func aHintInThePrimaryGetterCanExposeAffinity(redraw: Bool) throws {
        let editor = LastReturnEditor(usingTextLayoutManager: false)
        editor.string = "red red"
        let host = try AppKitHost(editor)
        defer { host.close() }
        let item = try host.byRole(.textArea).exactlyOne()
        try item.focus()
        let range = NSRange(location: 0, length: 3)
        editor.setSelectedRange(range, affinity: .downstream, stillSelecting: false)
        var changes = 0
        var nested = 0
        let result = try item.sampleSelection {
            editor.onPrimary = {
                changes += 1
                editor.setSelectedRange(range, affinity: .upstream, stillSelecting: true)
                editor.onList = { nested += 1 }
                if redraw { editor.window?.viewsNeedDisplay = true }
                editor.onList = nil
            }
            editor.needsLayout = true
            try #require(changes == 1 && editor.selectionAffinity == .upstream)
            editor.setSelectedRange(range, affinity: .downstream, stillSelecting: true)
        }
        #expect(nested == 0 && !result.observedRangeChange)
        #expect(result.observedAffinityChange == redraw && result.skippedGetterHint == redraw)
        try host.checkIsolation()
    }

    @Test(arguments: Stage.allCases)
    func movementInsideTheDeferredGetter(stage: Stage) throws {
        let editor = LastReturnEditor(usingTextLayoutManager: false)
        editor.string = "red red"
        let host = try AppKitHost(editor)
        defer { host.close() }
        let item = try host.byRole(.textArea).exactlyOne()
        try item.focus()
        let first = NSRange(location: 0, length: 3)
        let last = NSRange(location: 4, length: 3)
        editor.setSelectedRange(first, affinity: .downstream, stillSelecting: false)
        var calls = 0
        var writes = 0
        func arm() {
            editor.onList = {
                editor.onList = {
                    editor.window?.viewsNeedDisplay = true
                    editor.onList = {
                        writes += 1
                        editor.setSelectedRange(last, affinity: .downstream, stillSelecting: true)
                    }
                }
            }
        }
        if stage == .before { arm() }
        expectFailure(.stale) {
            _ = try item.sampleSelection {
                calls += 1
                if stage != .before { arm() }
                if stage == .during {
                    editor.needsLayout = true
                    try #require(writes == 1 && editor.selectedRange() == last)
                    editor.setSelectedRange(first, affinity: .downstream, stillSelecting: true)
                }
            }
        }
        #expect(writes == 1 && calls == (stage == .before ? 0 : 1))
        #expect(editor.selectedRange() == (stage == .during ? first : last))
        try host.checkIsolation()
    }

    @Test func aReturningGetterCannotRequestUnlimitedChecks() throws {
        let editor = LastReturnEditor(usingTextLayoutManager: false)
        editor.string = "red red"
        let host = try AppKitHost(editor)
        defer { host.close() }
        let item = try host.byRole(.textArea).exactlyOne()
        try item.focus()
        var reads = 0
        func invalidate() {
            editor.onList = {
                reads += 1
                if reads < 10 { invalidate() }
                editor.window?.viewsNeedDisplay = true
            }
        }
        let result = try item.sampleSelection {
            invalidate()
            editor.needsLayout = true
            editor.onList = nil
        }
        #expect(reads == 3 && result.intermediateCount == 3)
        #expect(result.skippedGetterHint && !result.observedRangeChange && !result.observedAffinityChange)
        try host.checkIsolation()
    }
}

private final class LastReturnEditor: NSTextView {
    var onList: (() -> Void)?
    var onSide: (() -> Void)?
    var onPrimary: (() -> Void)?
    var contradict = false
    var denied = false
    var restrictedReads = 0

    override func isAccessibilitySelectorAllowed(_ selector: Selector) -> Bool {
        if denied && selector == #selector(NSAccessibilityProtocol.accessibilitySelectedTextRange) {
            return false
        }
        return super.isAccessibilitySelectorAllowed(selector)
    }

    override var selectedRanges: [NSValue] {
        get {
            if denied { restrictedReads += 1 }
            let answer = super.selectedRanges
            let callback = onList
            onList = nil
            callback?()
            return answer
        }
        set { super.selectedRanges = newValue }
    }

    override var selectionAffinity: NSSelectionAffinity {
        if denied { restrictedReads += 1 }
        let answer = super.selectionAffinity
        let callback = onSide
        onSide = nil
        callback?()
        return answer
    }

    override func selectedRange() -> NSRange {
        if denied { restrictedReads += 1 }
        let answer = super.selectedRange()
        let callback = onPrimary
        onPrimary = nil
        callback?()
        return contradict ? NSRange(location: 4, length: 3) : answer
    }
}
