// SPDX-FileCopyrightText: 2026 AppKitTesting contributors
// SPDX-License-Identifier: MPL-2.0

import AppKit
import AppKitTesting
import Testing

@MainActor
struct SelectionAffinityTests {
    @Test(arguments: [false, true])
    func lastLookupCanChangeOnlyAffinity(textKit2: Bool) throws {
        let editor = AffinityEditor(usingTextLayoutManager: textKit2)
        editor.setAccessibilityLabel("Draft")
        editor.string = "alpha"
        let host = try AppKitHost(editor)
        defer { host.close() }
        let item = try host.byRole(.textArea, name: "Draft").exactlyOne()
        try item.focus()
        let range = NSRange(location: 2, length: 0)
        editor.setSelectedRange(range, affinity: .downstream, stillSelecting: false)
        editor.beforeReturn = {
            editor.onLabel = {
                editor.setSelectedRange(range, affinity: .upstream, stillSelecting: true)
            }
        }
        defer {
            editor.beforeReturn = nil
            editor.onLabel = nil
        }
        expectFailure(.stale) { _ = try item.textSelection }
        #expect(editor.selectedRange() == range && editor.selectionAffinity == .upstream)
        try host.checkIsolation()
    }

    @Test(arguments: [false, true])
    func affinityCanChangeWhileTheRangeIsReturning(textKit2: Bool) throws {
        let editor = AffinityEditor(usingTextLayoutManager: textKit2)
        editor.string = "ab🦊e\u{301}界x"
        let host = try AppKitHost(editor)
        defer { host.close() }
        let item = try host.byRole(.textArea).exactlyOne()
        try item.focus()
        for length in [0, 2] {
            let range = NSRange(location: 2, length: length)
            editor.setSelectedRange(range, affinity: .downstream, stillSelecting: false)
            let first = try item.textSelection
            editor.beforeReturn = {
                editor.setSelectedRange(range, affinity: .upstream, stillSelecting: true)
            }
            defer { editor.beforeReturn = nil }
            expectFailure(.stale) { _ = try item.textSelection }
            #expect(editor.beforeReturn == nil)
            #expect(editor.selectedRange() == range && editor.selectionAffinity == .upstream)
            editor.setSelectedRange(range, affinity: .upstream, stillSelecting: false)
            let last = try item.textSelection
            #expect(first.nativeAffinity == .downstream && last.nativeAffinity == .upstream)
            #expect(first.range == last.range && first.text == last.text)
            #expect(first != last)
        }
    }

    @Test(arguments: [false, true])
    func centerCannotOverwriteANewerAffinityOrAcceptTheWrongOne(textKit2: Bool) throws {
        for before in [true, false] {
            let editor = AffinityEditor(usingTextLayoutManager: textKit2)
            editor.isRichText = false
            editor.string = "MMMM"
            editor.font = .systemFont(ofSize: 13)
            editor.alignment = .center
            let host = try AppKitHost(editor, size: NSSize(width: 270, height: 20))
            defer { host.close() }
            let item = try host.byRole(.textArea).exactlyOne()
            try item.focus()
            let original = NSRange(location: 1, length: 0)
            editor.setSelectedRange(original, affinity: .downstream, stillSelecting: false)
            editor.flipDuringLookup = before
            editor.intercept = true
            editor.reversePlacement = !before
            expectFailure(before ? .stale : .rejected) { try item.placeCaretAtCenter() }
            #expect(editor.offers == (before ? 0 : 1))
            #expect(editor.selectionAffinity == .upstream)
            #expect(editor.selectedRange() == (before ? original : NSRange(location: 2, length: 0)))
            try host.checkIsolation()
        }
    }

    @Test(arguments: [false, true], [false, true])
    func equalSnapshotsCannotPredictTheActiveEnd(textKit2: Bool, resize: Bool) throws {
        let prefix = "alpha beta gamma ab"
        let suffix = "e\u{301}界x"
        let seed = prefix + "🦊" + suffix
        let fox = NSRange(location: prefix.utf16.count, length: 2)
        let edge = NSRange(location: NSMaxRange(fox), length: 0)

        func exercise(restoring affinity: NSSelectionAffinity?) throws -> Element.TextSelection {
            let editor = NSTextView(usingTextLayoutManager: textKit2)
            editor.string = seed
            editor.font = .monospacedSystemFont(ofSize: 14, weight: .regular)
            editor.isHorizontallyResizable = false
            editor.isVerticallyResizable = false
            editor.textContainer?.widthTracksTextView = true
            let size = NSSize(width: 340, height: 140)
            let container = NSView(frame: NSRect(origin: .zero, size: size))
            editor.frame = container.bounds
            editor.autoresizingMask = [.width]
            container.addSubview(editor)
            let host = try AppKitHost(container, size: size)
            defer { host.close() }
            let item = try host.byRole(.textArea).exactlyOne()
            try item.focus()
            if let affinity {
                // A separate control starts with the same range and affinity.
                editor.setSelectedRange(fox, affinity: affinity, stillSelecting: false)
            } else {
                editor.setSelectedRange(edge)
                try host.pressKey(.leftArrow, modifiers: .shift)
            }
            let before = try item.textSelection
            try #require(before.range == fox && before.text == "🦊")
            if resize {
                func rowOffset() throws -> CGFloat {
                    if !textKit2, let container = editor.textContainer {
                        editor.layoutManager?.ensureLayout(for: container)
                    }
                    let start = editor.firstRect(
                        forCharacterRange: NSRange(location: 0, length: 1), actualRange: nil)
                    let match = editor.firstRect(forCharacterRange: fox, actualRange: nil)
                    try #require(!start.isEmpty && !match.isEmpty)
                    return abs(match.midY - start.midY)
                }
                try #require(try rowOffset() < 3)
                try host.resize(to: NSSize(width: 140, height: 140))
                try #require(try rowOffset() > 10)
                try #require(try item.textSelection == before)
            }
            try host.pressKey(.rightArrow, modifiers: .shift)
            let after = try item.textSelection
            let extended = NSRange(location: fox.location, length: 4)
            try #require(after.range == (affinity == nil ? edge : extended))
            try host.typePrintableASCII("x")
            let expected = affinity == nil ? prefix + "🦊x" + suffix : prefix + "x界x"
            #expect(editor.string.utf16.elementsEqual(expected.utf16))
            #expect((editor.textLayoutManager != nil) == textKit2)
            try host.checkIsolation()
            return before
        }
        let directed = try exercise(restoring: nil)
        let affinity = try #require(directed.nativeAffinity)
        let restored = try exercise(restoring: affinity)
        #expect(restored == directed)
    }
}

private final class AffinityEditor: NSTextView {
    var onLabel: (() -> Void)?
    override func accessibilityLabel() -> String? {
        let change = onLabel
        onLabel = nil
        change?()
        return super.accessibilityLabel()
    }
    var beforeReturn: (() -> Void)?
    var reads = 0
    var flipDuringLookup = false
    var reversePlacement = false
    var intercept = false
    var offers = 0
    override func characterIndexForInsertion(at point: NSPoint) -> Int {
        let index = super.characterIndexForInsertion(at: point)
        if flipDuringLookup {
            flipDuringLookup = false
            super.setSelectedRange(selectedRange(), affinity: .upstream, stillSelecting: false)
        }
        return index
    }
    override func setSelectedRange(_ range: NSRange, affinity: NSSelectionAffinity, stillSelecting: Bool) {
        if intercept { offers += 1 }
        super.setSelectedRange(
            range, affinity: reversePlacement ? .upstream : affinity, stillSelecting: stillSelecting)
    }
    override func accessibilitySelectedTextRange() -> NSRange {
        let r = super.accessibilitySelectedTextRange()
        if let change = beforeReturn {
            reads += 1
            if reads == 3 {
                reads = 0
                beforeReturn = nil
                change()
            }
        }
        return r
    }
}
