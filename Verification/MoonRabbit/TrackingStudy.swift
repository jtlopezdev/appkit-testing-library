// SPDX-FileCopyrightText: 2026 AppKitTesting contributors
// SPDX-License-Identifier: MPL-2.0

import AppKit
import AppKitTesting
import Testing

@testable import MoonRabbit

@MainActor
@Suite(.serialized)
struct TrackingStudy {
    private enum Mode: String, CaseIterable {
        case control, attempts, primary, ranges, installed, restored
    }

    @Test func scenarios() async throws {
        for mode in ["control", "changes", "writes", "restored"] {
            for name in ["idle", "same", "round", "side", "other", "forward", "forwardSame"] {
                try await find(mode, name)
            }
        }
        for mode in Mode.allCases {
            for (name, target) in [
                ("stable", "A"), ("same", "A"), ("refused", "B"), ("notified", "B"),
                ("first", "B"), ("second", "B"), ("wrapped", "B"), ("emoji", "K"),
                ("decomposed", "D"), ("multiple", "M"), ("separator", "S"), ("secondary", "X"),
                ("affinity", "A"), ("seam", "W"), ("repaint", "B"), ("stays", "B"),
            ] {
                try await run(mode, name, target)
            }
        }
    }

    private func run(_ mode: Mode, _ name: String, _ target: String) async throws {
        let fixture = try HostedTerminal(setup: SelectionPage.command)
        let pane = fixture.left
        let view = pane.terminal
        defer {
            view.clipboard.releaseGlobally()
            fixture.close()
        }
        try await SelectionPage.waitForTail(fixture)
        let session = try #require(view.fileSession)
        try #require(view.liveFind == nil && view.textLayoutManager == nil)
        let page = try SelectionPage(pane)
        let focus = try pane.element.watchFocus { view.fileSession }
        let start = name == "seam" ? "L" : "A"
        try page.select(start, in: view)
        let first = try page.span(start)
        let next = try page.proposal(target, from: first)
        let original = try pane.element.textSelection
        try #require(original.nativeAffinity == .upstream && view.selectionAffinity == .upstream)
        let selected = try #require(first.text)
        try #require(original.range == first.logical[0] && original.text.utf16.elementsEqual(selected.utf16))
        let reference = session.watchSelectedReference()
        try #require(reference(false))
        var trace = [String]()

        func measure() throws {
            try #require(view.restoringSelection == (name == "repaint"))
            let phase = name == "first" ? 1 : name == "second" ? 2 : 3
            var reads = 0
            var reports = 0
            var attempts = 0
            var notices = 0
            let notice: @MainActor @Sendable () -> Void = { notices += 1 }
            let center = NotificationCenter.default
            let token = center.addObserver(
                forName: NSTextView.didChangeSelectionNotification, object: view, queue: nil
            ) { _ in MainActor.assumeIsolated { notice() } }
            defer {
                center.removeObserver(token)
                view.studyRange = nil
                view.studyChange = nil
                view.studyAttempt = nil
                view.studyRefuse = false
            }
            func report() {
                reports += 1
                Element.TextSelection.reportChange(in: view)
            }
            view.studyAttempt = {
                attempts += 1
                if mode == .attempts { report() }
            }
            if mode == .primary || mode == .ranges || mode == .installed {
                view.studyChange = { primary, ranges, side in
                    if mode == .primary ? primary : ranges || (mode == .installed && side) { report() }
                }
            }
            let tracking = name != "notified"
            let side: NSSelectionAffinity = name == "affinity" ? .downstream : .upstream
            view.studyRange = { reported in
                reads += 1
                guard reads == phase else { return }
                view.studyRange = nil
                #expect(reported == first.logical[0])
                guard name != "stable" else { return }
                view.studyRefuse = name == "refused"
                view.setSelectedRanges(
                    next.native.map { NSValue(range: $0) }, affinity: side, stillSelecting: tracking)
                view.studyRefuse = false
                if name == "refused" {
                    page.check(first, side: .upstream, in: view)
                    trace.append(start + "u")
                    return
                }
                page.check(next, side: side, in: view)
                trace.append(target + (view.selectionAffinity == .upstream ? "u" : "d"))
                if name != "stays" && name != "same" {
                    view.setSelectedRange(first.native[0], affinity: .upstream, stillSelecting: tracking)
                    page.check(first, side: .upstream, in: view)
                    trace.append(start + "u")
                }
            }
            let result: String
            do {
                let reading = try pane.element.textSelection
                try #require(reading == original)
                result = "ok"
            } catch let failure as AppKitTestError {
                result = failure.reason.rawValue
            }
            try #require(view.studyRange == nil && reads == phase)
            let now = page.identify(view)
            try #require(now == (name == "stays" ? target : start) && view.selectionAffinity == .upstream)
            let retained = reference(false)
            trace.append("return")
            let row =
                "ATL tracking \(mode) \(name) \(result) at=\(reads) attempts=\(attempts) reports=\(reports)"
                + " notices=\(notices) reference=\(retained) events=\(trace.joined(separator: ","))"
            // End tracking only after recording the verdict and independent witnesses.
            if tracking && attempts > 0 && name != "refused" {
                view.setSelectedRange(view.selectedRange(), affinity: .upstream, stillSelecting: false)
            }
            try focus.verify()
            try page.checkVisibleSelection(now, in: pane)
            print(row)
        }

        if name == "repaint" {
            let storage = try #require(view.textStorage)
            let ink = try #require(
                storage.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor)
            view.studyRestoring = {
                view.studyRestoring = nil
                do { try measure() } catch { Issue.record(error) }
            }
            defer { view.studyRestoring = nil }
            let light = view.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .aqua
            view.appearance = try #require(NSAppearance(named: light ? .darkAqua : .aqua))
            let after = try #require(
                storage.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor)
            try #require(ink != after && storage === view.textStorage && view.studyRestoring == nil)
        } else {
            try measure()
        }
        let end = name == "stays" ? target : start
        try #require(page.identify(view) == end && view.liveFind == nil)
        try page.checkVisibleSelection(end, in: pane)
        try page.verify(in: pane)
        try focus.verify()
        try fixture.host.checkIsolation()
    }

}

extension TrackingStudy {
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
        var reports = 0
        var notices = 0
        let notice: @MainActor @Sendable () -> Void = { notices += 1 }
        let center = NotificationCenter.default
        let token = center.addObserver(
            forName: NSTextView.didChangeSelectionNotification, object: editor, queue: nil
        ) { _ in MainActor.assumeIsolated { notice() } }
        defer {
            center.removeObserver(token)
            cell.studyRange = nil
        }
        // This test owns each synchronous writer. Report only after checking
        // the requested installation, without substituting a new field editor.
        func install(_ range: NSRange, _ affinity: NSSelectionAffinity) {
            let old = editor.selectedRanges
            let before = editor.selectionAffinity
            editor.setSelectedRange(range, affinity: affinity, stillSelecting: true)
            writes += 1
            #expect(
                editor.selectedRanges.map(\.rangeValue) == [range] && editor.selectionAffinity == affinity)
            let changed = old != editor.selectedRanges || before != editor.selectionAffinity
            if mode == "writes" || (mode == "changes" && changed) {
                reports += 1
                Element.TextSelection.reportChange(in: editor)
            }
        }
        cell.studyRange = { reported in
            reads += 1
            guard reads == 3 else { return }
            cell.studyRange = nil
            #expect(reported == fox)
            switch name {
            case "idle", "forward": return
            case "other":
                let prior = terminal.selectedRange()
                let next = NSRange(location: 0, length: 2)
                terminal.setSelectedRange(next, affinity: .upstream, stillSelecting: true)
                #expect(terminal.selectedRange() == next && prior != next)
                Element.TextSelection.reportChange(in: terminal)
                return
            case "round": install(other, side)
            case "side": install(fox, side == .upstream ? .downstream : .upstream)
            default: break
            }
            install(fox, side)
        }
        let result: String
        do {
            let read = try field.textSelection
            try #require(read == original)
            result = "ok"
        } catch let failure as AppKitTestError {
            result = failure.reason.rawValue
        }
        try #require(reads == 3)
        try #require(cell.studyRange == nil)
        try #require(notices == 0)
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
            "ATL findEdge \(mode) \(name) \(result) writes=\(writes) reports=\(reports) \(movement) \(effect)"
        )
    }
}
