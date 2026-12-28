// SPDX-FileCopyrightText: 2026 AppKitTesting contributors
// SPDX-License-Identifier: MPL-2.0

import AppKit
import AppKitTesting
import Testing

@MainActor
struct ReplyTests {
    @Test func anAnswerCanOutliveTheFocusThatProducedIt() throws {
        let first = NSTextField(string: "Original")
        let other = NSTextField(string: "New")
        first.setAccessibilityLabel("First")
        other.setAccessibilityLabel("Other")
        let root = NSStackView(views: [first, other])
        let host = try AppKitHost(root)
        defer { host.close() }
        let input = try host.byRole(.textField, name: "First").exactlyOne()
        try input.focus()
        let watch = try input.watchFocus()
        var reads = 0
        let unchanged = try watch.read { first.accessibilityValue() }
        #expect(unchanged == "Original")
        expectFailure(.noFocus) {
            _ = try watch.read {
                reads += 1
                let answer = first.accessibilityValue()
                try host.byRole(.textField, name: "Other").exactlyOne().focus()
                try input.focus()
                return answer
            }
        }
        #expect(try input.isFocused)
        expectFailure(.noFocus) { try watch.read { reads += 1 } }
        #expect(reads == 1)
        #expect(try host.byRole(.textField, name: "Other").exactlyOne().atLookup.value == "New")
    }

    @Test func aThrowingReadStillRecordsATransientDocumentChange() throws {
        let field = NSTextField(string: "")
        field.setAccessibilityLabel("Query")
        let host = try AppKitHost(field)
        defer { host.close() }
        let input = try host.byRole(.textField, name: "Query").exactlyOne()
        try input.focus()
        let original = NSObject()
        var document = original
        let watch = try input.watchFocus { document }
        enum ReadFailure: Error { case interrupted }
        #expect(throws: ReadFailure.interrupted) { try watch.read { throw ReadFailure.interrupted } }
        expectFailure(.stale) {
            try watch.read {
                document = NSObject()
                throw ReadFailure.interrupted
            }
        }
        document = original
        expectFailure(.stale) { try watch.verify() }
    }

    @Test func aGuardedReadChecksTheHostButCannotDetectANewerQueryByIdentity() throws {
        let field = NSTextField(string: "")
        field.setAccessibilityLabel("Query")
        let host = try AppKitHost(field)
        defer { host.close() }
        let query = try host.byRole(.textField, name: "Query").exactlyOne()
        try query.focus()
        let document = NSObject()
        let watch = try query.watchFocus { document }
        try query.typePrintableASCII("a")
        let answer = try watch.read {
            let snapshot = try host.byRole(.textField, name: "Query").exactlyOne().atLookup.value
            try query.typePrintableASCII("b")
            return snapshot
        }
        #expect(answer == "a")
        #expect(try host.byRole(.textField, name: "Query").exactlyOne().atLookup.value == "ab")
        expectFailure(.closed) {
            _ = try watch.read {
                host.close()
                return answer
            }
        }
        expectFailure(.closed) { _ = try watch.read { Issue.record("Read after close") } }
    }

    @Test func nestedRepliesUnwindBeforeTheOuterCallbackReturns() throws {
        let field = NSTextField(string: "")
        field.setAccessibilityLabel("Query")
        let host = try AppKitHost(field)
        defer { host.close() }
        let query = try host.byRole(.textField, name: "Query").exactlyOne()
        try query.focus()
        let queue = try ReplyQueue<String, Void>(in: host)
        let center = NotificationCenter.default
        let observer = center.addObserver(
            forName: NSControl.textDidChangeNotification, object: field, queue: nil
        ) { _ in
            MainActor.assumeIsolated {
                #expect(queue.activeIndices == [0])
                queue.capture("nested") {
                    #expect(queue.activeIndices == [0, 2])
                    #expect(queue.returnOrder.isEmpty)
                    #expect(queue.pendingIndices == [1])
                }
                #expect(throws: Never.self) { try queue.respond(to: 2, with: ()) }
            }
        }
        defer { center.removeObserver(observer) }
        queue.capture("outer") {
            #expect(throws: Never.self) { try query.typePrintableASCII("x") }
            #expect(queue.returnOrder == [2] && queue.activeIndices == [0])
        }
        queue.capture("later") { #expect(queue.activeIndices == [1]) }
        try queue.respond(to: 0, with: ())
        try queue.respond(to: 1, with: ())
        #expect(queue.activeIndices.isEmpty)
        #expect(queue.deliveryOrder == [0, 2, 1])
        #expect(queue.returnOrder == [2, 0, 1])
        #expect(try host.byRole(.textField, name: "Query").exactlyOne().atLookup.value == "x")
    }

    @Test func isolationChecksCanDeliverOtherRepliesOutsideTheReservedCallback() throws {
        _ = NSApplication.shared
        let window = ReplyWindow()
        defer { window.close() }
        let host = try AppKitHost(window: window)
        defer { host.close() }
        let queue = try ReplyQueue<Int, Int>(in: host)
        var receipts: [Int] = []
        queue.capture(0) { value in
            #expect(queue.activeIndices == [0] && queue.returnOrder == [1])
            receipts.append(value)
            window.onCheck = {
                window.onCheck = nil
                // Postflight is inside respond(), outside callback 0.
                #expect(queue.activeIndices.isEmpty && queue.returnOrder == [1, 0])
                #expect(throws: Never.self) { try queue.respond(to: 2, with: 30) }
            }
        }
        queue.capture(1) { value in
            #expect(queue.activeIndices == [1] && queue.returnOrder.isEmpty)
            receipts.append(value)
        }
        queue.capture(2) { value in
            #expect(queue.activeIndices == [2] && queue.returnOrder == [1, 0])
            receipts.append(value)
        }
        defer { window.onCheck = nil }
        window.onCheck = {
            window.onCheck = nil
            // Preflight has consumed the index but has not entered callback 0.
            #expect(queue.pendingIndices == [1, 2] && queue.activeIndices.isEmpty)
            expectFailure(.stale) { try queue.respond(to: 0, with: 2) }
            #expect(throws: Never.self) { try queue.respond(to: 1, with: 20) }
        }
        try queue.respond(to: 0, with: 10)
        #expect(receipts == [20, 10, 30])
        #expect(queue.activeIndices.isEmpty && queue.pendingIndices.isEmpty)
        #expect(queue.deliveryOrder == [1, 0, 2] && queue.returnOrder == [1, 0, 2])
    }

    @Test func aReplyCannotDeliverIfPreflightClosesTheBorrowedWindow() throws {
        _ = NSApplication.shared
        let window = ReplyWindow()
        let host = try AppKitHost(window: window)
        defer { host.close() }
        let queue = try ReplyQueue<Int, Void>(in: host)
        queue.capture(0) { Issue.record("Expired during validation") }
        window.onCheck = {
            window.onCheck = nil
            window.close()
        }
        expectFailure(.closed) { try queue.respond(to: 0, with: ()) }
        #expect(queue.deliveryOrder.isEmpty)
        #expect(queue.activeIndices.isEmpty && queue.returnOrder.isEmpty)
    }

    @Test func verificationChecksIsolationBeforeReadingTheTrackedDocument() throws {
        _ = NSApplication.shared
        let window = ReplyWindow()
        defer { window.close() }
        let field = NSTextField(string: "")
        field.setAccessibilityLabel("Query")
        window.contentView?.addSubview(field)
        let host = try AppKitHost(window: window)
        defer { host.close() }
        let input = try host.byRole(.textField, name: "Query").exactlyOne()
        try input.focus()
        let document = NSObject()
        var reads = 0
        let watch = try input.watchFocus {
            reads += 1
            return document
        }
        reads = 0
        window.reporting = true
        expectFailure(.isolation) { try watch.verify() }
        window.reporting = false
        #expect(reads == 0)
    }

    @Test func identicalRequestsKeepDistinctOneShotRepliesEvenDuringDelivery() throws {
        let host = try AppKitHost(NSView())
        defer { host.close() }
        let queue = try ReplyQueue<String, Int>(in: host)
        var receipts: [Int] = []
        queue.capture("secret") { receipts.append($0) }
        queue.capture("secret") { value in
            receipts.append(value)
            expectFailure(.stale) { try queue.respond(to: 1, with: -1) }
            queue.capture("secret") { receipts.append($0) }
            #expect(queue.pendingIndices == [0, 2])
            do { try queue.respond(to: 2, with: 30) } catch { Issue.record(error) }
        }
        #expect(queue.requests == ["secret", "secret"])
        #expect(Mirror(reflecting: queue).children.isEmpty)
        for index in [-1, 2] {
            let message = expectFailure(.stale) { try queue.respond(to: index, with: 1) }
            #expect(!message.contains("secret"))
        }
        try queue.respond(to: 1, with: 20)
        try queue.respond(to: 0, with: 10)
        expectFailure(.stale) { try queue.respond(to: 0, with: 11) }
        #expect(receipts == [20, 30, 10])
        #expect(queue.deliveryOrder == [1, 2, 0])
        #expect(queue.pendingIndices.isEmpty)
    }

    @Test func closingDuringDeliveryDropsOtherCallbacksAndExpiresFutureCaptures() throws {
        let host = try AppKitHost(NSView())
        defer { host.close() }
        let queue = try ReplyQueue<Int, Void>(in: host)
        weak var held: NSObject?
        do {
            let token = NSObject()
            held = token
            queue.capture(0) {
                host.close()
                #expect(queue.activeIndices == [0] && queue.returnOrder.isEmpty)
            }
            queue.capture(1) { _ = withExtendedLifetime(token) { Issue.record("Unexpected reply") } }
        }
        #expect(held != nil)
        expectFailure(.closed) { try queue.respond(to: 0, with: ()) }
        #expect(held == nil)
        queue.capture(2) { Issue.record("Expired capture") }
        #expect(queue.requests == [0, 1])
        #expect(queue.activeIndices.isEmpty && queue.returnOrder == [0])
        #expect(queue.pendingIndices.isEmpty)
        #expect(queue.deliveryOrder == [0])
        expectFailure(.closed) { try queue.respond(to: 1, with: ()) }
        expectFailure(.closed) { _ = try ReplyQueue<Int, Void>(in: host) }
    }

    @Test func aFailedPreflightConsumesOnlyThatRequest() throws {
        _ = NSApplication.shared
        let window = ReplyWindow()
        defer { window.close() }
        let host = try AppKitHost(window: window)
        defer { host.close() }
        let queue = try ReplyQueue<Int, Void>(in: host)
        queue.capture(0) { Issue.record("Failed preflight") }
        queue.capture(1) { window.reporting = true }
        window.reporting = true
        expectFailure(.isolation) { try queue.respond(to: 0, with: ()) }
        window.reporting = false
        expectFailure(.stale) { try queue.respond(to: 0, with: ()) }
        #expect(queue.pendingIndices == [1])
        expectFailure(.isolation) { try queue.respond(to: 1, with: ()) }
        window.reporting = false
        #expect(queue.deliveryOrder == [1])
        #expect(queue.returnOrder == [1] && queue.activeIndices.isEmpty)
        #expect(queue.pendingIndices.isEmpty)
    }

    @Test(arguments: [false, true])
    func aBorrowedWindowCanCloseWithItsContentIntact(duringDelivery: Bool) throws {
        _ = NSApplication.shared
        let window = ReplyWindow()
        let host = try AppKitHost(window: window)
        defer { host.close() }
        let queue = try ReplyQueue<Int, Void>(in: host)
        queue.capture(0) { window.close() }
        if !duringDelivery { window.close() }
        expectFailure(.closed) { try queue.respond(to: 0, with: ()) }
        #expect(queue.deliveryOrder == (duringDelivery ? [0] : []))
        #expect(queue.pendingIndices.isEmpty)
    }

    @Test func aReturnToTheSameFieldEditorCannotRestoreTheWatch() throws {
        let first = NSTextField(string: "")
        let next = NSTextField(string: "")
        first.setAccessibilityLabel("A")
        next.setAccessibilityLabel("B")
        let root = NSView()
        root.addSubview(first)
        root.addSubview(next)
        let host = try AppKitHost(root)
        defer { host.close() }
        let field = try host.byRole(.textField, name: "A").exactlyOne()
        try field.focus()
        let watch = try field.watchFocus()
        try field.typePrintableASCII("x")
        let editor = try #require(first.currentEditor())
        #expect(root.window?.makeFirstResponder(editor) == true)
        try watch.verify()
        try host.byRole(.textField, name: "B").exactlyOne().focus()
        #expect(next.currentEditor() === editor)
        try field.focus()
        #expect(first.currentEditor() === editor)
        #expect(try field.isFocused)
        expectFailure(.noFocus) { try watch.verify() }
        let fresh = try field.watchFocus()
        first.setAccessibilityEnabled(false)
        expectFailure(.disabled) { try fresh.verify() }
        host.close()
        expectFailure(.closed) { try watch.verify() }
    }

    @Test func samplingDetectsAnInterveningBorrowedWindowChange() throws {
        _ = NSApplication.shared
        let window = ReplyWindow()
        defer { window.close() }
        let field = NSTextField(string: "")
        field.setAccessibilityLabel("Query")
        window.contentView?.addSubview(field)
        let host = try AppKitHost(window: window)
        defer { host.close() }
        let input = try host.byRole(.textField, name: "Query").exactlyOne()
        expectFailure(.noFocus) { _ = try input.watchFocus() }
        try input.focus()
        let watch = try input.watchFocus()
        window.didMove = { [weak watch] in watch?.sample() }
        #expect(window.makeFirstResponder(nil))
        try input.focus()
        #expect(try input.isFocused)
        expectFailure(.noFocus) { try watch.verify() }
        let fresh = try input.watchFocus()
        window.close()
        expectFailure(.closed) { try fresh.verify() }
    }

    @Test func matchingDocumentNamesAndRebindingDoNotResetTheWatch() throws {
        let field = NSTextField(string: "")
        field.setAccessibilityLabel("Query")
        let host = try AppKitHost(field)
        defer { host.close() }
        let input = try host.byRole(.textField, name: "Query").exactlyOne()
        try input.focus()
        var document: NSMutableString?
        expectFailure(.stale) { _ = try input.watchFocus(tracking: { document }) }
        document = NSMutableString(string: "same title")
        let watch = try input.watchFocus { document }
        let original = document
        document = NSMutableString(string: "same title")
        #expect(document == original && document !== original)
        watch.sample()
        document = original
        #expect(try input.isFocused)
        expectFailure(.stale) { try watch.verify() }
        document = NSMutableString(string: "private name")
        weak var weakDocument: NSMutableString?
        weakDocument = document
        let fresh = try input.watchFocus { document }
        try fresh.verify()
        document = nil
        #expect(weakDocument == nil)
        let message = expectFailure(.stale) { try fresh.verify() }
        #expect(!message.contains("private name"))
        #expect(Mirror(reflecting: watch).children.isEmpty)
    }
}

private final class ReplyWindow: NSWindow {
    var reporting = false
    var didMove: (() -> Void)?
    var onCheck: (() -> Void)?
    override var isKeyWindow: Bool {
        onCheck?()
        return reporting || super.isKeyWindow
    }
    override func makeFirstResponder(_ responder: NSResponder?) -> Bool {
        let result = super.makeFirstResponder(responder)
        didMove?()
        return result
    }
    init() {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 250, height: 100),
            styleMask: .titled, backing: .buffered, defer: false)
        isReleasedWhenClosed = false
    }
}
