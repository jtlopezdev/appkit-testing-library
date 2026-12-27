// SPDX-FileCopyrightText: 2026 AppKitTesting contributors
// SPDX-License-Identifier: MPL-2.0

import AppKit
import AppKitTesting
import Testing

@MainActor
struct SelectionTrackingTests {
    @Test(arguments: [false, true], ["range", "affinity", "secondary", "same", "unreported"])
    func changesInsideTheLastGetter(textKit2: Bool, change: String) throws {
        let editor = TrackingEditor(usingTextLayoutManager: textKit2)
        let word = "🦊e\u{301}界"
        editor.string = word + "\n" + word
        let first = NSRange(location: 0, length: word.utf16.count)
        let other = NSRange(location: first.length + 1, length: first.length)
        let host = try AppKitHost(editor)
        defer { host.close() }
        let item = try host.byRole(.textArea).exactlyOne()
        try item.focus()
        editor.setSelectedRange(first, affinity: .downstream, stillSelecting: false)
        let original = try item.textSelection
        let middle: [NSRange]
        switch change {
        case "secondary": middle = [first, other]
        case "affinity", "same": middle = [first]
        default: middle = [other]
        }
        let side: NSSelectionAffinity = change == "affinity" ? .upstream : .downstream
        editor.reports = change != "unreported"
        editor.changes = 0
        editor.duringRange = {
            editor.setSelectedRanges(middle.map { NSValue(range: $0) }, affinity: side, stillSelecting: true)
            #expect(editor.selectedRanges.map(\.rangeValue) == middle && editor.selectionAffinity == side)
            editor.setSelectedRange(first, affinity: .downstream, stillSelecting: true)
        }
        defer { editor.duringRange = nil }
        if change == "same" || change == "unreported" {
            #expect(try item.textSelection == original)
        } else {
            let message = expectFailure(.stale) { _ = try item.textSelection }
            #expect(!message.contains(word))
        }
        #expect(editor.changes == (change == "same" ? 0 : 2))
        #expect(editor.reads == 3 && editor.duringRange == nil)
        #expect(editor.selectedRanges.map(\.rangeValue) == [first] && editor.selectionAffinity == .downstream)
        #expect(try item.textSelection == original)
        editor.setSelectedRange(first, affinity: .downstream, stillSelecting: false)
        try host.typePrintableASCII("x")
        #expect(editor.string.utf16.elementsEqual(("x\n" + word).utf16))
        #expect((editor.textLayoutManager != nil) == textKit2)
        try host.checkIsolation()
    }

    @Test(arguments: [false, true], ["idle", "same", "strict", "round"])
    func reassertingTheSameSelectionCanResetTheActiveEnd(textKit2: Bool, action: String) throws {
        let editor = TrackingEditor(usingTextLayoutManager: textKit2)
        editor.string = "a🦊e\u{301}界x🦊"
        let host = try AppKitHost(editor)
        defer { host.close() }
        let item = try host.byRole(.textArea).exactlyOne()
        try item.focus()
        let first = NSRange(location: 1, length: 2)
        let edge = NSRange(location: 3, length: 0)
        editor.setSelectedRange(edge)
        try host.pressKey(.leftArrow, modifiers: .shift)
        let original = try item.textSelection
        let side = editor.selectionAffinity
        try #require(original.range == first && original.nativeAffinity == side)
        editor.changes = 0
        editor.duringRange = {
            if action == "idle" { return }
            if action == "round" {
                let last = NSRange(location: 7, length: 2)
                editor.setSelectedRange(last, affinity: side, stillSelecting: true)
                #expect(editor.selectedRange() == last)
            }
            editor.setSelectedRange(first, affinity: side, stillSelecting: true)
            // A fixture can require an uninterrupted keyboard selection even
            // if a writer reinstalls precisely the same range and affinity.
            if action == "strict" { Element.TextSelection.reportChange(in: editor) }
        }
        defer { editor.duringRange = nil }
        if action == "strict" || action == "round" {
            expectFailure(.stale) { _ = try item.textSelection }
        } else {
            #expect(try item.textSelection == original)
        }
        try #require(editor.reads == 3 && editor.changes == (action == "round" ? 2 : 0))
        try #require(try item.textSelection == original)
        try host.pressKey(.rightArrow, modifiers: .shift)
        let next = action == "idle" ? edge : NSRange(location: 1, length: 4)
        try #require(try item.textSelection.range == next)
        try host.typePrintableASCII("x")
        let expected = action == "idle" ? "a🦊xe\u{301}界x🦊" : "ax界x🦊"
        #expect(editor.string.utf16.elementsEqual(expected.utf16))
        #expect((editor.textLayoutManager != nil) == textKit2)
        try host.checkIsolation()
    }

    @Test(arguments: [false, true])
    func nestedReadsAreInvalidatedOnlyForTheReportedEditor(other: Bool) throws {
        let editor = TrackingEditor(usingTextLayoutManager: false)
        let neighbor = TrackingEditor(usingTextLayoutManager: true)
        let panel = NSView()
        for (index, view) in [editor, neighbor].enumerated() {
            view.string = "one two"
            view.setAccessibilityLabel(index == 0 ? "First" : "Second")
            view.frame = NSRect(x: 10, y: 10 + 80 * index, width: 200, height: 60)
            panel.addSubview(view)
        }
        let host = try AppKitHost(panel)
        defer { host.close() }
        let item = try host.byRole(.textArea, name: "First").exactlyOne()
        try item.focus()
        let a = NSRange(location: 0, length: 3)
        let b = NSRange(location: 4, length: 3)
        for view in [editor, neighbor] {
            view.setSelectedRange(a, affinity: .downstream, stillSelecting: false)
        }
        let target = other ? neighbor : editor
        target.changes = 0
        let original = try item.textSelection
        editor.duringRange = {
            editor.reads = 0
            editor.duringRange = {
                target.setSelectedRange(b, affinity: .downstream, stillSelecting: true)
                target.setSelectedRange(a, affinity: .downstream, stillSelecting: true)
            }
            if other {
                #expect(throws: Never.self) { try #require(item.textSelection == original) }
            } else {
                expectFailure(.stale) { _ = try item.textSelection }
            }
        }
        defer { editor.duringRange = nil }
        if other {
            #expect(try item.textSelection == original)
        } else {
            expectFailure(.stale) { _ = try item.textSelection }
        }
        try #require(target.changes == 2 && editor.duringRange == nil)
        #expect(try item.textSelection == original)
        try host.checkIsolation()
    }

    @Test(arguments: [false, true])
    func aFieldEditorCanReportDuringTheInitialLookup(other: Bool) throws {
        let field = ReportingField(string: "one two")
        field.setAccessibilityLabel("Query")
        let host = try AppKitHost(field)
        defer { host.close() }
        let item = try host.byRole(.textField, name: "Query").exactlyOne()
        try item.focus()
        let view = try #require(field.currentEditor() as? NSTextView)
        let target = other ? NSTextView() : view
        if other { target.string = "one two" }
        let first = NSRange(location: 0, length: 3)
        let next = NSRange(location: 4, length: 3)
        view.setSelectedRange(first, affinity: .upstream, stillSelecting: false)
        let original = try item.textSelection
        field.duringLookup = {
            for range in [next, first] {
                target.setSelectedRange(range, affinity: .upstream, stillSelecting: true)
                #expect(target.selectedRange() == range)
                Element.TextSelection.reportChange(in: target)
            }
        }
        defer { field.duringLookup = nil }
        if other {
            #expect(try item.textSelection == original)
        } else {
            expectFailure(.stale) { _ = try item.textSelection }
        }
        #expect(field.duringLookup == nil && field.currentEditor() === view)
        #expect(try item.textSelection == original)
        try host.checkIsolation()
    }

    @Test(arguments: [false, true], [false, true])
    func anInterruptedConfirmationDoesNotRetry(textKit2: Bool, center: Bool) throws {
        let editor = TrackingEditor(usingTextLayoutManager: textKit2)
        editor.isRichText = false
        editor.string = "MMMM"
        editor.font = .systemFont(ofSize: 13)
        editor.alignment = .center
        let host = try AppKitHost(editor, size: NSSize(width: 270, height: 20))
        defer { host.close() }
        let item = try host.byRole(.textArea).exactlyOne()
        try item.focus()
        let start = NSRange(location: 1, length: 0)
        let result = center ? NSRange(location: 2, length: 0) : NSRange(location: 0, length: 4)
        editor.setSelectedRange(start)
        editor.completed = 0
        editor.duringRange = {
            let side = editor.selectionAffinity
            #expect(editor.selectedRange() == result)
            editor.setSelectedRange(start, affinity: side, stillSelecting: true)
            editor.setSelectedRange(result, affinity: side, stillSelecting: true)
        }
        defer { editor.duringRange = nil }
        expectFailure(.rejected) {
            if center { try item.placeCaretAtCenter() } else { try item.selectAllText() }
        }
        #expect(editor.completed == 1 && editor.duringRange == nil && editor.reads == 3)
        #expect(try item.textSelection.range == result)
        try host.checkIsolation()
    }
}

private final class ReportingField: NSTextField {
    var duringLookup: (() -> Void)?

    override func accessibilityLabel() -> String? {
        let result = super.accessibilityLabel()
        let action = duringLookup
        duringLookup = nil
        action?()
        return result
    }
}

private final class TrackingEditor: NSTextView {
    var duringRange: (() -> Void)?
    var reads = 0
    var reports = true
    var changes = 0
    var completed = 0

    override func setSelectedRanges(_ ranges: [NSValue], affinity: NSSelectionAffinity, stillSelecting: Bool)
    {
        let previous = super.selectedRanges
        let side = super.selectionAffinity
        super.setSelectedRanges(ranges, affinity: affinity, stillSelecting: stillSelecting)
        if !stillSelecting { completed += 1 }
        if previous != super.selectedRanges || side != super.selectionAffinity {
            changes += 1
            if reports { Element.TextSelection.reportChange(in: self) }
        }
    }

    override func accessibilitySelectedTextRange() -> NSRange {
        let range = super.accessibilitySelectedTextRange()
        if let action = duringRange {
            reads += 1
            if reads == 3 {
                duringRange = nil
                action()
            }
        }
        return range
    }
}
