// SPDX-FileCopyrightText: 2026 AppKitTesting contributors
// SPDX-License-Identifier: MPL-2.0

import AppKit
import AppKitTesting
import Testing

// A borrowed window can run fixture code even when asked about isolation.
// Derive the number of reads from a control. Each injection gets a new host.
final class BoundaryWindow: NSWindow {
    private(set) var reads = 0
    private var index: Int?
    private var callback: (() -> Void)?
    var offer: (() -> Void)?

    init() {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 360, height: 210), styleMask: .titled,
            backing: .buffered, defer: false)
        isReleasedWhenClosed = false
    }

    func arm(at index: Int?, _ callback: @escaping () -> Void) {
        reads = 0
        self.index = index
        self.callback = callback
    }

    func disarm() {
        callback = nil
        offer = nil
    }

    override var isKeyWindow: Bool {
        reads += 1
        if index == reads {
            let fire = callback
            callback = nil
            fire?()
        }
        return super.isKeyWindow
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard let offer else { return super.performKeyEquivalent(with: event) }
        offer()
        return false
    }
}

private final class ReadingDocument: NSTextView {
    var deliveries: [Bool] = []
    override func keyDown(with event: NSEvent) {
        deliveries.append(window?.firstResponder === self)
        super.keyDown(with: event)
    }
}

@MainActor
struct DeliveryBoundaryTests {
    @Test(arguments: [true, false])
    func aLateButtonBindingStopsTheWindowOffer(arrow: Bool) throws {
        _ = NSApplication.shared
        let last = try offer(arrow: arrow, changingAt: nil)
        try #require(last > 0)
        _ = try offer(arrow: arrow, changingAt: last)
    }

    private func offer(arrow: Bool, changingAt index: Int?) throws -> Int {
        let window = BoundaryWindow()
        defer { window.close() }
        let field = NSTextField(string: "draft")
        field.frame = NSRect(x: 20, y: 20, width: 120, height: 30)
        field.setAccessibilityLabel("Draft")
        window.contentView?.addSubview(field)
        let button = NSButton(title: "Other", target: nil, action: nil)
        window.contentView?.addSubview(button)
        let prepared = try PreparedWindow(window)
        let host = prepared.host
        defer { host.close() }
        let source = try host.byRole(.textField, name: "Draft").exactlyOne()
        try source.focus()
        var offeredAt = 0
        window.offer = { offeredAt = window.reads }
        window.arm(at: index) {
            button.keyEquivalent = arrow ? "\u{f702}" : "f"
            button.keyEquivalentModifierMask = .command
        }
        defer { window.disarm() }
        let result = Result {
            if arrow { return try host.performWindowKeyEquivalent(commandArrow: .leftArrow) }
            return try source.performFocusedWindowKeyEquivalent(command: "f")
        }
        if index != nil {
            #expect(!button.keyEquivalent.isEmpty)
            #expect(throws: PreparedWindow.Failure.invalidBinding) { try result.get() }
            #expect(offeredAt == 0)
        } else {
            _ = try result.get()
        }
        return offeredAt
    }

    @Test func navigationRequiresTheOriginalFocusedDocument() throws {
        _ = NSApplication.shared
        let reads = try navigate(at: nil)
        try #require(reads > 0)
        for index in 1...reads {
            _ = try autoreleasepool { try navigate(at: index) }
        }
    }

    private func navigate(at index: Int?) throws -> Int {
        let window = BoundaryWindow()
        defer { window.close() }
        let scroll = NSScrollView(frame: NSRect(x: 10, y: 10, width: 240, height: 140))
        let document = ReadingDocument(frame: scroll.bounds)
        document.isEditable = false
        document.isRichText = false
        document.string = String(repeating: "line\n", count: 80)
        scroll.documentView = document
        window.contentView?.addSubview(scroll)
        let prepared = try PreparedWindow(window)
        defer { prepared.host.close() }
        try prepared.focusForReading(document)
        var fired = false
        window.arm(at: index) {
            fired = true
            #expect(window.makeFirstResponder(nil))
        }
        defer { window.disarm() }
        let result = Result { try prepared.navigate(.end, in: document) }
        let reads = window.reads
        window.disarm()
        #expect(fired == (index != nil))
        if let index {
            #expect(document.deliveries.isEmpty || document.deliveries == [true], "Read \(index)")
            if case .success = result { Issue.record("Accepted lost document focus at read \(index)") }
        } else {
            _ = try result.get()
            #expect(document.deliveries == [true])
        }
        try prepared.host.checkIsolation()
        return reads
    }

    enum Selection: CaseIterable, Sendable { case all, caret, menu }

    @Test(arguments: Selection.allCases)
    func selectionNeverFollowsASharedEditor(_ operation: Selection) throws {
        _ = NSApplication.shared
        let reads = try select(operation, at: nil)
        try #require(reads > 0)
        for index in 1...reads {
            _ = try autoreleasepool { try select(operation, at: index) }
        }
    }

    private func select(_ operation: Selection, at index: Int?) throws -> Int {
        let window = BoundaryWindow()
        defer { window.close() }
        let first = NSTextField(string: "draft")
        let next = NSTextField(string: "other")
        for (field, y) in [(first, 30), (next, 100)] {
            field.frame = NSRect(x: 20, y: y, width: 120, height: 30)
            field.setAccessibilityLabel(field.stringValue)
            window.contentView?.addSubview(field)
        }
        let prepared = try PreparedWindow(window)
        defer { prepared.host.close() }
        let source = try prepared.host.byRole(.textField, name: "draft").exactlyOne()
        try source.focus()
        let editor = try #require(first.currentEditor() as? NSTextView)
        editor.setSelectedRange(NSRange(location: 0, length: 0))
        let menu = NSMenu()
        let item = menu.addItem(
            withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        let sentinel = NSRange(location: 1, length: 2)
        var fired = false
        window.arm(at: index) {
            fired = true
            #expect(window.makeFirstResponder(next))
            #expect(next.currentEditor() === editor)
            editor.setSelectedRange(sentinel)
        }
        defer { window.disarm() }
        let result = Result {
            switch operation {
            case .all: try source.selectAllText()
            case .caret: try source.placeCaretAtCenter()
            case .menu: try prepared.verifySelectAll(item, in: source)
            }
        }
        let reads = window.reads
        window.disarm()
        #expect(fired == (index != nil))
        if next.currentEditor() === editor {
            #expect(
                editor.selectedRange() == sentinel, "\(operation) reached the other field at \(index ?? 0)")
            if case .success = result {
                Issue.record("Accepted \(operation) after transfer at \(index ?? 0)")
            }
        } else if index == nil || operation == .caret {
            // A center click can legitimately acquire focus during setup.
            if index == nil { try result.get() }
            if case .success = result {
                #expect(first.currentEditor() === editor)
                #expect(
                    editor.selectedRange()
                        == NSRange(
                            location: operation == .caret ? 5 : 0,
                            length: operation == .caret ? 0 : 5))
            }
        } else {
            Issue.record("The new client lost its editor")
        }
        #expect(first.stringValue == "draft" && next.stringValue == "other")
        try prepared.host.checkIsolation()
        return reads
    }

    enum Change: CaseIterable, Sendable {
        case transfer, disable, rename, shortcut, answer, focusExcursion, documentExcursion
        case moveDuringVerification, replaceDuringVerification
    }

    @Test(arguments: Change.allCases)
    func aLastIsolationReadCannotAuthorizeTheWrongClient(_ change: Change) throws {
        _ = NSApplication.shared
        let reads = try trial(change, at: nil)
        try #require(reads > 0)
        for index in 1...reads {
            _ = try autoreleasepool { try trial(change, at: index) }
        }
    }

    private func trial(_ change: Change, at index: Int?) throws -> Int {
        let window = BoundaryWindow()
        defer { window.close() }
        let first = NSTextField(string: "")
        let next = NSTextField(string: "")
        first.frame = NSRect(x: 20, y: 30, width: 120, height: 30)
        next.frame = NSRect(x: 20, y: 100, width: 120, height: 30)
        first.setAccessibilityLabel("One")
        next.setAccessibilityLabel("Two")
        window.contentView?.addSubview(first)
        window.contentView?.addSubview(next)
        let host = try AppKitHost(window: window)
        defer { host.close() }
        let original = try host.byRole(.textField, name: "One").exactlyOne()
        try original.focus()
        let initial = NSObject()
        var document = initial
        let watch = try original.watchFocus { document }
        var offered: [Bool] = []
        window.offer = {
            offered.append((window.firstResponder as? NSTextView)?.delegate === first)
        }
        defer { window.disarm() }
        var fired = false
        var beforeInvalidation: String?
        window.arm(at: index) {
            fired = true
            switch change {
            case .documentExcursion:
                document = NSObject()
                watch.sample()
                document = initial
            case .replaceDuringVerification:
                document = NSObject()
            case .disable, .rename:
                beforeInvalidation = first.stringValue
                if change == .disable {
                    first.isEnabled = false
                } else {
                    first.setAccessibilityLabel("Reused")
                }
            case .transfer, .shortcut, .answer, .focusExcursion, .moveDuringVerification:
                #expect(window.makeFirstResponder(next))
                if change == .focusExcursion {
                    watch.sample()
                    #expect(window.makeFirstResponder(first))
                }
            }
        }
        var failure: AppKitTestError?
        do {
            switch change {
            case .transfer, .disable, .rename: try original.typePrintableASCII("a")
            case .answer: _ = try original.performFocusedWindowKeyEquivalent(command: "f")
            case .shortcut: try original.verifyWindowDeclines(command: "f") { true }
            case .focusExcursion, .documentExcursion, .moveDuringVerification, .replaceDuringVerification:
                try watch.verify()
            }
        } catch let error as AppKitTestError { failure = error }
        let reads = window.reads
        window.disarm()
        try host.checkIsolation()
        #expect(next.stringValue.isEmpty, "Wrong client at read \(index ?? 0)")
        #expect(offered.isEmpty || offered == [true], "Wrong shortcut recipient at read \(index ?? 0)")
        if let index {
            #expect(fired, "Missed read \(index)")
            #expect(failure != nil, "Accepted \(change) at read \(index)")
            if change == .documentExcursion { #expect(failure?.reason == .stale) }
            if change == .focusExcursion { #expect(failure?.reason == .noFocus) }
            if let beforeInvalidation { #expect(first.stringValue == beforeInvalidation) }
            if change == .moveDuringVerification {
                #expect(window.makeFirstResponder(first))
                expectFailure(.noFocus) { try watch.verify() }
            }
            if change == .replaceDuringVerification {
                document = initial
                expectFailure(.stale) { try watch.verify() }
            }
        } else {
            #expect(failure == nil)
            if change == .shortcut || change == .answer { #expect(offered == [true]) }
            if [.transfer, .disable, .rename].contains(change) { #expect(first.stringValue == "a") }
        }
        return reads
    }
}
