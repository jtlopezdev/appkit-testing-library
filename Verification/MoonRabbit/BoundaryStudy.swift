// SPDX-FileCopyrightText: 2026 AppKitTesting contributors
// SPDX-License-Identifier: MPL-2.0

import AppKit
import AppKitTesting
import Testing

@testable import MoonRabbit

@MainActor
@Suite(.serialized)
struct BoundaryStudy {
    @Test func boundaries() async throws {
        for action in [Action.type, .offer, .direct, .selectMenu] {
            for shared in [false, true] {
                let count = try await editor(action, shared: shared)
                try #require(count > 0)
                // Each injection stops its own read counter at the handoff.
                // Export those observations separately from the control count.
                var reached: [String] = []
                for index in 1...count {
                    let observed = try await editor(action, at: index, shared: shared)
                    reached.append(String(observed))
                }
                let kind = shared ? "shared" : "separate"
                let prefix = "SWEEP \(action.rawValue) \(kind) \(count) fresh transfers"
                print("\(prefix) reached=\(reached.joined(separator: ","))")
                print("ATL \(action.rawValue) \(kind) routed=original transfers=blocked")
            }
        }
        for handled in [false, true] {
            _ = try await editor(.consumption, handled: handled)
        }
        for kind in [Action.focus, .document] {
            let count = try await editor(kind)
            try #require(count > 0)
            _ = try await editor(kind, at: count)
        }
        for variant in ["target", "selector", "restored"] { try await menu(variant) }
        let entry = try await layer()
        try #require(entry > 0)
        _ = try await layer(at: entry)
    }

    private enum Action: String {
        case type, offer, direct, selectMenu, consumption, focus, document
        var selecting: Bool { self == .direct || self == .selectMenu }
    }

    // FindSearchCell has a private editor. Test the native handoff and a
    // second client explicitly configured to borrow that editor separately.
    private func editor(_ action: Action, at step: Int? = nil, handled: Bool = false, shared: Bool = false)
        async throws -> Int
    {
        let fixture = try HostedTerminal()
        defer { fixture.close() }
        try await fixture.waitForOutput("latest line")
        let window = try #require(fixture.window as? TerminalWindow)
        let terminal = fixture.left.terminal
        let session = try #require(terminal.fileSession)
        let field = try fixture.openFind()
        let editor = try #require(window.firstResponder as? NSTextView)
        let client = try #require(editor.delegate as? NSTextField)
        if action.selecting {
            try field.typePrintableASCII("line")
            try #require(editor.selectedRange() == NSRange(location: 4, length: 0))
        }
        let otherValue = action.selecting ? "next" : ""
        let sentinel = NSRange(location: 1, length: 2)
        let other = NSTextField(string: otherValue)
        if shared {
            let cell = BorrowingCell(textCell: otherValue)
            cell.borrowed = editor
            other.cell = cell
            other.isEditable = true
        }
        other.frame = NSRect(x: 5, y: 5, width: 140, height: 25)
        other.setAccessibilityLabel("Other client")
        window.contentView?.addSubview(other)
        let watch = try field.watchFocus { terminal.fileSession }
        let replacement = action == .document ? PrismSession(frame: terminal.frame) : nil
        defer { replacement?.close() }
        var offers: [Bool] = []
        var reads = 0
        var fired = false
        window.studyOffer = {
            offers.append(window.firstResponder === editor && editor.delegate === client)
            return handled
        }
        window.studyRead = {
            reads += 1
            guard reads == step else { return }
            fired = true
            window.studyRead = nil
            if let replacement {
                terminal.fileSession = replacement
                watch.sample()
                terminal.fileSession = session
            } else {
                #expect(window.makeFirstResponder(other))
                #expect(other.currentEditor() != nil && window.firstResponder === other.currentEditor())
                #expect((other.currentEditor() === editor) == shared)
                if action.selecting { other.currentEditor()?.selectedRange = sentinel }
                if action == .focus {
                    watch.sample()
                    #expect(window.makeFirstResponder(client))
                }
            }
        }
        defer {
            window.studyRead = nil
            window.studyOffer = nil
        }
        var error: AppKitTestError?
        var answer: Bool?
        do {
            switch action {
            case .type: try field.typePrintableASCII("z")
            case .direct: try field.selectAllText()
            case .selectMenu: try fixture.selectAll(in: field)
            case .offer, .consumption: answer = try field.performFocusedWindowKeyEquivalent(command: "a")
            case .focus, .document: try watch.verify()
            }
        } catch let failure as AppKitTestError { error = failure }
        window.studyRead = nil
        window.studyOffer = nil
        try fixture.host.checkIsolation()
        try #require(other.stringValue == otherValue)
        try #require(offers.isEmpty || offers == [true])
        if step != nil {
            try #require(fired)
            if action.selecting {
                try #require(error?.reason == .noFocus || error?.reason == .rejected)
                try #require(other.currentEditor()?.selectedRange == sentinel)
            } else {
                try #require(error?.reason == (action == .document ? .stale : .noFocus))
            }
            if action == .focus || action == .document {
                try #require(try field.isFocused)
                try #require(terminal.fileSession === session)
                let reason = try #require(error?.reason.rawValue)
                print("ATL watch \(action.rawValue) \(reason)")
            }
        } else {
            if let error { throw error }
            if action == .type {
                try #require(try fixture.host.searchField("Find in Terminal").atLookup.value == "z")
            }
            if action.selecting {
                try #require(try field.textSelection.text == "line")
                try #require(editor.selectedRange() == NSRange(location: 0, length: 4))
            }
            if action == .offer || action == .consumption {
                try #require(offers == [true] && answer == handled)
                if action == .consumption {
                    print("ATL consumption \(answer == true ? "handled" : "declined") count=\(offers.count)")
                }
            }
        }
        return reads
    }

    private func menu(_ variant: String) async throws {
        let fixture = try HostedTerminal()
        defer { fixture.close() }
        try await fixture.waitForOutput("latest line")
        if variant == "restored" {
            let field = try fixture.openFind()
            try #require(try field.isFocused)
            print("ATL menu restored focused")
            return
        }
        let app = fixture.application
        let root = try #require(app.makeMenu(windowMenu: app.makeWindowMenu()) as? TerminalMainMenu)
        let find = try #require(root.item(withTitle: "Edit")?.submenu?.item(withTitle: "Find")?.submenu)
        let item = try #require(find.item(withTitle: "Find…"))
        let spy = BoundaryReceiver()
        let action = item.action
        item.representedObject = spy
        root.studyRebind = {
            if variant == "target" {
                item.target = spy
            } else {
                item.action = #selector(TerminalApplicationDelegate.studyOtherFind(_:))
            }
            return {
                item.action = action
                item.target = app
            }
        }
        defer { root.studyRebind = nil }
        let failure = #expect(throws: AppKitTestError.self) {
            try fixture.prepared.verify(.init("f", keyCode: 3), in: root, item: item, target: app) {
                spy.calls == 1
            }
        }
        try #require(failure?.reason == .rejected && spy.calls == 1)
        try #require(item.action == action && item.target === app)
        try #require(try fixture.host.byRole(.textField, name: "Find in Terminal").all().isEmpty)
        try fixture.host.checkIsolation()
        print("ATL menu \(variant) rejected")
    }

    private func layer(at step: Int? = nil) async throws -> Int {
        let fixture = try HostedTerminal()
        defer { fixture.close() }
        try await fixture.waitForOutput("latest line")
        let window = try #require(fixture.window as? TerminalWindow)
        let pane = fixture.left
        pane.terminal.wantsLayer = true
        _ = try pane.element.sampleDrawing()
        var reads = 0
        var entry = 0
        var fired = false
        window.studyRead = {
            reads += 1
            if step == reads {
                fired = true
                pane.terminal.needsDisplay = true
            }
        }
        defer { window.studyRead = nil }
        do {
            let flags = try fixture.host.observeLayerInvalidation(of: [pane.element]) { entry = reads }
            try #require(step == nil && flags == [false])
            print("ATL layer clean \(flags[0])")
        } catch let error as AppKitTestError where error.reason == .rejected {
            try #require(step != nil && fired && entry == 0)
            print("ATL layer dirty rejected")
        }
        return entry
    }
}

private final class BorrowingCell: NSTextFieldCell {
    weak var borrowed: NSTextView?
    override func fieldEditor(for controlView: NSView) -> NSTextView? { borrowed }
}

@MainActor
private final class BoundaryReceiver: NSObject {
    var calls = 0
    @objc func findInTerminal(_ sender: NSMenuItem) { calls += 1 }
}

extension TerminalApplicationDelegate {
    @objc fileprivate func studyOtherFind(_ sender: NSMenuItem) {
        (sender.representedObject as? BoundaryReceiver)?.calls += 1
    }
}
