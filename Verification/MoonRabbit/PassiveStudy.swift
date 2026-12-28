// SPDX-FileCopyrightText: 2026 AppKitTesting contributors
// SPDX-License-Identifier: MPL-2.0

import AppKit
import AppKitTesting
import Testing

@testable import MoonRabbit

@MainActor
@Suite(.serialized)
struct PassiveStudy {
    @Test func scenarios() async throws {
        for mode in ["plain", "sampled", "restored"] {
            for name in [
                "idle", "same", "round", "side", "dirtySide", "dirtyRange", "stackSide", "stackRange",
                "other", "redraw", "layout",
                "typing", "forward", "forwardSame",
            ] {
                try await find(mode, name)
            }
            for (name, target) in [
                ("idle", "A"), ("same", "A"), ("redraw", "A"), ("layout", "A"),
                ("first", "B"), ("second", "B"), ("wrapped", "B"), ("emoji", "K"),
                ("decomposed", "D"), ("multiple", "M"), ("separator", "S"), ("secondary", "X"),
                ("affinity", "A"), ("seam", "W"), ("caret", "C"), ("normalized", "E"), ("caretSide", "I"),
            ] {
                try await run(mode, name, target)
            }
        }
    }

    // The only input to the observer is the element. The fault writer
    // verifies each intermediate state separately. No signalling setters.
    private func measure(
        _ mode: String, _ item: Element, _ editor: NSTextView,
        _ operation: () throws -> Void
    ) throws -> String {
        var notices = 0
        let notice: @MainActor @Sendable () -> Void = { notices += 1 }
        let center = NotificationCenter.default
        let token = center.addObserver(
            forName: NSTextView.didChangeSelectionNotification, object: editor, queue: nil
        ) { _ in MainActor.assumeIsolated { notice() } }
        defer { center.removeObserver(token) }
        let result: String
        if mode == "sampled" {
            let samples = try item.sampleSelection(during: operation)
            if samples.observedRangeChange || samples.observedAffinityChange {
                try #require(samples.intermediateCount > 0)
            }
            result = "range=\(samples.observedRangeChange) side=\(samples.observedAffinityChange)"
        } else {
            try operation()
            result = "off"
        }
        try #require(notices == 0)
        return result
    }

    private func run(_ mode: String, _ name: String, _ target: String) async throws {
        let fixture = try HostedTerminal(setup: SelectionPage.command)
        let pane = fixture.left
        let view = pane.terminal
        defer {
            view.clipboard.releaseGlobally()
            fixture.close()
        }
        try await SelectionPage.waitForTail(fixture)
        let session = try #require(view.fileSession)
        let page = try SelectionPage(pane)
        let focus = try pane.element.watchFocus { view.fileSession }
        try #require(view.layer != nil)
        try terminal(mode, name, target, "terminal", pane, page)
        try page.verify(in: pane)
        try focus.verify()
        try fixture.host.checkIsolation()

        // Render the identical machine viewport through the production
        // renderer in a fresh, independently hosted instance of the view.
        for kind in ["cold", "laid"] {
            let copy = PrismTerminalView(frame: view.bounds)
            defer { copy.clipboard.releaseGlobally() }
            let host = try AppKitHost(copy, size: view.bounds.size)
            defer { host.close() }
            let machine = session.machine
            copy.show(
                machine.viewport().map { $0.map(PrismViewCell.init) }, cursor: machine.cursor,
                joins: machine.viewportJoins, revision: page.revision)
            let item = try host.byRole(.textArea, name: "Terminal").exactlyOne()
            try #require(copy.window?.makeFirstResponder(copy) == true)
            try #require(copy.layer == nil)
            let isolated = HostedPane(element: item, terminal: copy)
            try terminal(mode, name, target, kind, isolated, page)
            try #require(try item.isFocused)
            try host.checkIsolation()
        }
        try page.verify(in: pane)
        try focus.verify()
        try fixture.host.checkIsolation()
    }

    private func terminal(
        _ mode: String, _ name: String, _ target: String, _ kind: String,
        _ pane: HostedPane, _ page: SelectionPage
    ) throws {
        let view = pane.terminal
        try #require(view.string.utf16.elementsEqual(page.physical.utf16))
        try #require(pane.output.utf16.elementsEqual(page.logical.utf16))
        try #require(view.joins == page.joins && view.displayedRevision == page.revision)
        let caret = name.hasPrefix("caret") || name == "normalized"
        let initial: NSSelectionAffinity = caret ? .downstream : .upstream
        let start = name == "caretSide" ? "I" : caret ? "E" : name == "seam" ? "L" : "A"
        let first = try page.span(start)
        if caret {
            view.setSelectedRange(first.native[0], affinity: initial, stillSelecting: false)
            try #require(page.identify(view) == start)
        } else {
            try page.select(start, in: view)
        }
        let next = try page.proposal(target, from: first)
        let original = caret ? nil : try pane.element.textSelection
        try #require(view.textLayoutManager == nil)
        let manager = try #require(view.layoutManager)
        let container = try #require(view.textContainer)
        if kind == "laid" { manager.ensureLayout(for: container) }
        let laid = manager.firstUnlaidCharacterIndex()
        try #require(laid == (kind == "cold" ? 0 : page.physical.utf16.count))
        let reference = view.watchSelectedReference(at: page.revision)
        try #require(view.selectionAffinity == initial && view.textLayoutManager == nil)
        try #require(view.selectedReferenceWatch === reference)
        let phase = caret || name == "first" ? 1 : name == "second" ? 2 : 3
        var reads = 0
        var trace = [String]()
        defer { view.studyRange = nil }
        let result = try measure(mode, pane.element, view) {
            view.studyRange = { reported in
                reads += 1
                guard reads == phase else { return }
                view.studyRange = nil
                #expect(reported == first.logical[0])
                switch name {
                case "idle": return
                case "redraw":
                    view.needsDisplay = true
                    return
                case "layout":
                    view.needsLayout = true
                    return
                default: break
                }
                let side: NSSelectionAffinity =
                    name == "affinity"
                    ? .downstream : (name == "normalized" || name == "caretSide") ? .upstream : initial
                view.setSelectedRanges(
                    next.native.map { NSValue(range: $0) }, affinity: side, stillSelecting: true)
                page.check(next, side: name == "normalized" ? initial : side, in: view)
                trace.append(target + (view.selectionAffinity == .upstream ? "u" : "d"))
                if name != "same" {
                    view.setSelectedRange(first.native[0], affinity: initial, stillSelecting: true)
                    page.check(first, side: initial, in: view)
                    trace.append(start + (view.selectionAffinity == .upstream ? "u" : "d"))
                }
            }
            if let original {
                try #require(try pane.element.textSelection == original)
            } else {
                // The terminal returns nil AXSelectedText at this caret.
                try #require(view.accessibilitySelectedTextRange() == first.logical[0])
            }
        }
        try #require(reads == phase && view.studyRange == nil)
        try #require(manager.firstUnlaidCharacterIndex() == laid)
        try #require(page.identify(view) == start && view.selectionAffinity == initial)
        let retained = view.selectedReferenceWatch === reference
        if !trace.isEmpty {
            view.setSelectedRange(first.native[0], affinity: initial, stillSelecting: false)
        }
        try #require(view.liveFind == nil && view.textLayoutManager == nil)
        try page.checkVisibleSelection(start, in: pane)
        try #require(view.string.utf16.elementsEqual(page.physical.utf16))
        try #require(pane.output.utf16.elementsEqual(page.logical.utf16))
        trace.append("return")
        print(
            "ATL passive \(mode) \(kind) \(name) \(result) at=\(reads) reference=\(retained) events=\(trace.joined(separator: ","))"
        )
    }
}

extension PassiveStudy {
    private func find(_ mode: String, _ name: String) async throws {
        let fixture = try HostedTerminal(setup: SelectionPage.command)
        let pane = fixture.left
        let terminal = pane.terminal
        defer {
            terminal.clipboard.releaseGlobally()
            fixture.close()
        }
        try await SelectionPage.waitForTail(fixture)
        let session = try #require(terminal.fileSession)
        let field = try fixture.openFind()
        let editor = try #require(fixture.window.firstResponder as? NSTextView)
        let client = try #require(editor.delegate as? NSSearchField)
        let cell = try #require(client.cell as? FindSearchCell)
        try #require(editor.isFieldEditor && client.currentEditor() === editor)
        let focus = try field.watchFocus { terminal.fileSession }
        let page = try SelectionPage(pane)
        let text = "a🦊e\u{301}界x🦊"
        try fixture.host.insertText(text)
        let fox = NSRange(location: 1, length: 2)
        let other = NSRange(location: 7, length: 2)
        let forward = name.hasPrefix("forward")
        editor.setSelectedRange(NSRange(location: forward ? 1 : 3, length: 0))
        try fixture.host.pressKey(forward ? .rightArrow : .leftArrow, modifiers: .shift)
        let original = try field.textSelection
        let side = editor.selectionAffinity
        try #require(original.range == fox && original.text == "🦊" && original.nativeAffinity == side)
        try #require(client.stringValue.utf16.elementsEqual(text.utf16) && editor.selectedRange() == fox)

        var reads = 0
        var writes = 0
        defer { cell.studyRange = nil }
        let manager = try #require(editor.textLayoutManager)
        func install(_ range: NSRange, _ affinity: NSSelectionAffinity) {
            editor.setSelectedRange(range, affinity: affinity, stillSelecting: true)
            writes += 1
            #expect(
                editor.selectedRanges.map(\.rangeValue) == [range] && editor.selectionAffinity == affinity)
        }
        let result = try measure(mode, field, editor) {
            cell.studyRange = { reported in
                reads += 1
                guard reads == 3 else { return }
                cell.studyRange = nil
                #expect(reported == fox)
                if name.hasPrefix("stack") { install(fox, side) }
                if name.hasPrefix("dirty") {
                    editor.needsLayout = true
                    #expect(editor.needsLayout)
                }
                switch name {
                case "idle", "forward": return
                case "other":
                    let prior = terminal.selectedRange()
                    let next = NSRange(location: 0, length: 2)
                    terminal.setSelectedRange(next, affinity: .upstream, stillSelecting: true)
                    #expect(terminal.selectedRange() == next && prior != next)
                    return
                case "redraw":
                    editor.needsDisplay = true
                    return
                case "layout":
                    editor.needsLayout = true
                    return
                case "typing":
                    editor.typingAttributes = [.foregroundColor: NSColor.blue]
                    return
                case "round", "dirtyRange", "stackRange": install(other, side)
                case "side", "dirtySide", "stackSide":
                    install(fox, side == .upstream ? .downstream : .upstream)
                default: break
                }
                install(fox, side)
            }
            try #require(try field.textSelection == original)
        }
        try #require(editor.textLayoutManager === manager)
        try #require(reads == 3)
        try #require(cell.studyRange == nil)
        try #require(try field.textSelection == original)
        try focus.verify()
        try fixture.host.pressKey(.rightArrow, modifiers: .shift)
        let moved = try field.textSelection
        let caret = NSRange(location: 3, length: 0)
        let extended = NSRange(location: 1, length: 4)
        try #require(moved.range == caret || moved.range == extended)
        try #require(moved.range == editor.selectedRange())
        let units = (text as NSString).substring(with: moved.range).utf16
        try #require(moved.text.utf16.elementsEqual(units))
        try field.typePrintableASCII("x")
        let value = client.stringValue
        try #require(value.utf16.elementsEqual(editor.string.utf16))
        let accessible = try fixture.host.byRole(.textField, name: "Find in Terminal").read()
        try #require(accessible.value?.utf16.elementsEqual(value.utf16) == true)
        try #require((moved.range == caret ? "a🦊xe\u{301}界x🦊" : "ax界x🦊").utf16.elementsEqual(value.utf16))
        try #require(
            editor.delegate === client && client.currentEditor() === editor
                && terminal.fileSession === session)
        try focus.verify()
        try page.verify(in: pane)
        try fixture.host.checkIsolation()
        let movement = moved.range == caret ? "collapse" : "extend"
        let effect = value.hasPrefix("a🦊") ? "insert" : "replace"
        print(
            "ATL passive \(mode) find \(name) \(result) writes=\(writes) \(movement) \(effect)"
        )
    }
}
