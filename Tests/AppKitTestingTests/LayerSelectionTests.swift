// SPDX-FileCopyrightText: 2026 AppKitTesting contributors
// SPDX-License-Identifier: MPL-2.0

import AppKit
import AppKitTesting
import Testing

@MainActor
struct LayerSelectionTests {
    @Test(arguments: [false, true], ["range", "secondary", "redraw", "same"])
    func silentReturnInALayerBackedEditor(dirty: Bool, change: String) throws {
        let view = NSTextView(usingTextLayoutManager: false)
        view.isVerticallyResizable = false
        view.wantsLayer = true
        view.string = "a🦊e\u{301}界x🦊"
        let host = try AppKitHost(view, size: NSSize(width: 500, height: 120))
        defer { host.close() }
        let item = try host.byRole(.textArea).exactlyOne()
        try item.focus()
        let first = NSRange(location: 1, length: 2)
        let other = NSRange(location: 7, length: 2)
        view.setSelectedRange(first, affinity: .downstream, stillSelecting: false)
        let layer = try #require(view.layer)
        _ = try item.sampleDrawing()
        if dirty { view.setNeedsDisplay(view.bounds) }
        let before = try item.textSelection
        try #require(layer.needsDisplay() == dirty)
        let samples = try item.sampleSelection {
            try #require(layer.needsDisplay() == dirty)
            if change == "redraw" {
                view.setNeedsDisplay(view.bounds)
                return
            }
            let middle = change == "range" ? [other] : change == "secondary" ? [first, other] : [first]
            view.setSelectedRanges(
                middle.map { NSValue(range: $0) }, affinity: .downstream, stillSelecting: true)
            try #require(view.selectedRanges.map(\.rangeValue) == middle)
            view.setSelectedRange(first, affinity: .downstream, stillSelecting: true)
        }
        let moved = change == "range" || change == "secondary"
        #expect(samples.observedRangeChange == moved)
        #expect(!samples.observedAffinityChange)
        if moved || change == "redraw" { #expect(samples.intermediateCount > 0) }
        #expect(view.layer === layer && view.textLayoutManager == nil)
        #expect(try item.textSelection == before)
        try host.typePrintableASCII("x")
        #expect(view.string.utf16.elementsEqual("axe\u{301}界x🦊".utf16))
        try host.checkIsolation()
    }
}

extension LayerSelectionTests {
    @Test func accessRevokedOnlyWhileInvalidatingALayer() throws {
        let view = LayerReader(usingTextLayoutManager: false)
        view.wantsLayer = true
        let host = try AppKitHost(view)
        defer { host.close() }
        let item = try host.byRole(.textArea).exactlyOne()
        try item.focus()
        let layer = try #require(view.layer)
        var calls = 0
        expectFailure(.unsupported) {
            _ = try item.sampleSelection {
                calls += 1
                view.denied = true
                layer.setNeedsDisplay(layer.bounds)
                view.denied = false
            }
        }
        #expect(view.deniedReads == 0 && calls == 1)
        let next = try item.sampleSelection { layer.setNeedsDisplay(layer.bounds) }
        #expect(next.intermediateCount > 0 && !next.observedRangeChange && !next.observedAffinityChange)
        try host.checkIsolation()
    }

    @Test func throwingInnerOperationPreservesTheOuterObserver() throws {
        enum Stop: Error { case requested }
        let view = LayerReader(usingTextLayoutManager: false)
        view.wantsLayer = true
        view.string = "red red"
        let host = try AppKitHost(view)
        defer { host.close() }
        let item = try host.byRole(.textArea).exactlyOne()
        try item.focus()
        let first = NSRange(location: 0, length: 3)
        let second = NSRange(location: 4, length: 3)
        view.setSelectedRange(first, affinity: .downstream, stillSelecting: false)
        let layer = try #require(view.layer)
        let delegate = layer.delegate
        let outer = try item.sampleSelection {
            #expect(throws: Stop.requested) {
                _ = try item.sampleSelection {
                    layer.setNeedsDisplay(layer.bounds)
                    throw Stop.requested
                }
            }
            view.setSelectedRange(second, affinity: .downstream, stillSelecting: true)
            try #require(view.selectedRange() == second)
            view.setSelectedRange(first, affinity: .downstream, stillSelecting: true)
        }
        #expect(outer.observedRangeChange && !outer.observedAffinityChange)
        #expect(view.layer === layer && layer.delegate === delegate)
        let reads = view.reads
        layer.setNeedsDisplay(layer.bounds)
        #expect(view.reads == reads)
        let quiet = try item.sampleSelection {}
        #expect(!quiet.observedRangeChange && !quiet.observedAffinityChange && quiet.intermediateCount == 0)
        try host.checkIsolation()
    }

    @Test func replacingTheBackingLayerCannotLeaveALiveObservation() throws {
        let view = LayerReader(usingTextLayoutManager: false)
        view.wantsLayer = true
        let host = try AppKitHost(view)
        defer { host.close() }
        let item = try host.byRole(.textArea).exactlyOne()
        try item.focus()
        let old = try #require(view.layer)
        expectFailure(.stale) {
            _ = try item.sampleSelection {
                view.wantsLayer = false
                try #require(view.layer !== old)
                old.setNeedsDisplay(old.bounds)
            }
        }
        let reads = view.reads
        old.setNeedsDisplay(old.bounds)
        #expect(view.reads == reads)
        try host.checkIsolation()
    }

    @Test func replacingTheLayerDuringTheLastReadFailsClosed() throws {
        let view = LayerReader(usingTextLayoutManager: false)
        view.wantsLayer = true
        let host = try AppKitHost(view)
        defer { host.close() }
        let item = try host.byRole(.textArea).exactlyOne()
        try item.focus()
        let old = try #require(view.layer)
        var calls = 0
        expectFailure(.stale) {
            _ = try item.sampleSelection {
                calls += 1
                view.onRead = { view.wantsLayer = false }
            }
        }
        #expect(calls == 1 && view.layer !== old)
        try host.checkIsolation()
    }
}

private final class LayerReader: NSTextView {
    var onRead: (() -> Void)?
    var denied = false
    var deniedReads = 0
    var reads = 0

    override func isAccessibilitySelectorAllowed(_ selector: Selector) -> Bool {
        if denied && selector == #selector(NSAccessibilityProtocol.accessibilitySelectedTextRange) {
            return false
        }
        return super.isAccessibilitySelectorAllowed(selector)
    }

    override var selectedRanges: [NSValue] {
        get {
            reads += 1
            if denied { deniedReads += 1 }
            let action = onRead
            onRead = nil
            action?()
            return super.selectedRanges
        }
        set { super.selectedRanges = newValue }
    }
}
