// SPDX-FileCopyrightText: 2026 AppKitTesting contributors
// SPDX-License-Identifier: MPL-2.0

import AppKit
import AppKitTesting
import Testing

@MainActor
struct PreparedWindowRoutingTests {
    private let find = PreparedWindow.Shortcut("f", keyCode: 3)

    @Test func aShortcutCannotSendAnActionIntoAnotherWindow() throws {
        let receiver = ShortcutReceiver()
        let foreign = fixture(receiver)
        defer { foreign.close() }
        let button = receiver.button()
        let window = fixture(button)
        defer { window.close() }
        let scope = try PreparedWindow(window)
        defer { scope.host.close() }
        #expect(throws: AppKitTestError.self) {
            try scope.verify(find, button: button) { receiver.calls == 1 }
        }
        #expect(receiver.calls == 0)
        let menu = NSMenu()
        let item = receiver.addItem(to: menu)
        #expect(throws: AppKitTestError.self) {
            try scope.verify(find, item: item, target: receiver) { receiver.calls > 0 }
        }
        #expect(receiver.calls == 0)
    }

    @Test func movingTheTargetDuringDeliveryInvalidatesTheResultWithoutRetrying() throws {
        let receiver = ShortcutReceiver()
        let foreign = fixture(NSView())
        defer { foreign.close() }
        let root = NSView()
        root.addSubview(receiver)
        let button = receiver.button()
        root.addSubview(button)
        let window = fixture(root)
        defer { window.close() }
        let scope = try PreparedWindow(window)
        defer { scope.host.close() }
        receiver.onReceive = { [weak receiver] in
            if let receiver { foreign.contentView?.addSubview(receiver) }
        }
        defer { receiver.onReceive = nil }
        #expect(throws: AppKitTestError.self) {
            try scope.verify(find, button: button) { receiver.calls == 1 }
        }
        #expect(receiver.calls == 1)
        root.addSubview(receiver)
        let menu = NSMenu()
        let item = receiver.addItem(to: menu)
        #expect(throws: AppKitTestError.self) {
            try scope.verify(find, item: item, target: receiver) { receiver.calls == 2 }
        }
        #expect(receiver.calls == 2)
    }

    @Test func duplicateWindowShortcutsMustFailBeforeEitherButtonActs() throws {
        let receiver = ShortcutReceiver()
        let window = fixture(receiver)
        defer { window.close() }
        let first = receiver.button()
        let other = receiver.button()
        receiver.addSubview(first)
        receiver.addSubview(other)
        let scope = try PreparedWindow(window)
        defer { scope.host.close() }
        #expect(throws: PreparedWindow.Failure.invalidBinding) {
            try scope.verify(find, button: other) { receiver.calls == 1 }
        }
        #expect(receiver.calls == 0)
    }

    @Test func submenuBindingsCanAlsoInterceptAShortcut() throws {
        let receiver = ShortcutReceiver()
        let window = fixture(receiver)
        defer { window.close() }
        let scope = try PreparedWindow(window)
        defer { scope.host.close() }
        let menu = NSMenu()
        let child = NSMenu()
        menu.addItem(withTitle: "More", action: nil, keyEquivalent: "").submenu = child
        _ = receiver.addItem(to: child)
        let item = receiver.addItem(to: menu)
        #expect(throws: PreparedWindow.Failure.invalidBinding) {
            try scope.verify(find, item: item, target: receiver) { receiver.calls == 1 }
        }
        #expect(receiver.calls == 0)
    }

    @Test func aDocumentGetterCannotTransferFocusToAnEditorBeforeTheFocusRequest() throws {
        let text = ReadingProbe()
        let scroll = NSScrollView()
        scroll.documentView = text
        let window = fixture(scroll)
        defer { window.close() }
        let other = NSTextField()
        window.contentView?.addSubview(other)
        let scope = try PreparedWindow(window)
        defer { scope.host.close() }
        text.isEditable = false
        text.isRichText = false
        text.onSecondRead = { other.selectText(nil) }
        #expect(throws: PreparedWindow.Failure.focusChanged) { try scope.focusForReading(text) }
        #expect(other.currentEditor() != nil)
        #expect(window.firstResponder === other.currentEditor())
    }

    @Test func aViewThatBecomesEditableCannotReceiveAReadOnlyKey() throws {
        let text = ReadingProbe()
        let scroll = NSScrollView()
        scroll.documentView = text
        let window = fixture(scroll)
        defer { window.close() }
        let scope = try PreparedWindow(window)
        defer { scope.host.close() }
        text.isEditable = false
        text.isRichText = false
        try scope.focusForReading(text)
        text.onSecondRead = { [weak text] in text?.isEditable = true }
        #expect(throws: PreparedWindow.Failure.unsupportedDocument) {
            try scope.navigate(.end, in: text)
        }
        #expect(text.deliveries == 0)
    }

    @Test func readingTheDocumentCannotRedirectTheValidatedKeyRoute() throws {
        let text = ReadingProbe()
        let scroll = NSScrollView()
        scroll.documentView = text
        let window = fixture(scroll)
        defer { window.close() }
        let foreign = fixture(NSView())
        defer { foreign.close() }
        let scope = try PreparedWindow(window)
        defer { scope.host.close() }
        text.isEditable = false
        text.isRichText = false
        try scope.focusForReading(text)
        let original = text.nextResponder
        defer { text.nextResponder = original }
        text.onSecondRead = { [weak text] in text?.nextResponder = foreign.contentView }
        #expect(throws: AppKitTestError.self) { try scope.navigate(.end, in: text) }
        #expect(text.deliveries == 0)
    }

    @Test func aButtonCannotReportAnEnabledStateThatChangedWhileReadingItsKey() throws {
        let button = ChangingButton()
        let window = fixture(button)
        defer { window.close() }
        let scope = try PreparedWindow(window)
        defer { scope.host.close() }
        button.change = { [weak button] in button?.isEnabled = false }
        #expect(throws: AppKitTestError.self) { try scope.snapshot(of: button) }
        #expect(!button.isEnabled)
    }

    @Test func aShortcutCannotBorrowTheEventWindowOfAnotherFixture() throws {
        let receiver = ShortcutReceiver()
        let foreign = fixture(NSView())
        defer { foreign.close() }
        let window = NumberProbe(
            contentRect: foreign.frame, styleMask: .titled, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        window.contentView = receiver
        let scope = try PreparedWindow(window)
        defer { scope.host.close() }
        let menu = NSMenu()
        let item = receiver.addItem(to: menu)
        window.reportedNumber = foreign.windowNumber
        defer { window.reportedNumber = nil }
        #expect(throws: AppKitTestError.self) {
            try scope.verify(find, item: item, target: receiver) { receiver.calls == 1 }
        }
        #expect(receiver.calls == 0)
    }

    private func fixture(_ view: NSView) -> NSWindow {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 300, height: 160),
            styleMask: .titled, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = view
        view.layoutSubtreeIfNeeded()
        return window
    }
}

@MainActor
private final class ShortcutReceiver: NSView {
    var calls = 0
    var onReceive: (() -> Void)?
    @objc func receive(_ sender: Any?) {
        calls += 1
        onReceive?()
    }

    func button() -> NSButton {
        let button = NSButton(title: "Find", target: self, action: #selector(receive))
        button.keyEquivalent = "f"
        button.keyEquivalentModifierMask = .command
        return button
    }

    func addItem(to menu: NSMenu) -> NSMenuItem {
        let item = menu.addItem(withTitle: "Find", action: #selector(receive), keyEquivalent: "f")
        item.target = self
        return item
    }
}

@MainActor
private final class ReadingProbe: NSTextView {
    var deliveries = 0
    var reads = 0
    var onSecondRead: (() -> Void)? { didSet { reads = 0 } }

    override var string: String {
        get {
            reads += 1
            if reads == 2 {
                let callback = onSecondRead
                onSecondRead = nil
                callback?()
            }
            return super.string
        }
        set { super.string = newValue }
    }

    override func keyDown(with event: NSEvent) { deliveries += 1 }
}

@MainActor
private final class ChangingButton: NSButton {
    var change: (() -> Void)?
    override var keyEquivalent: String {
        get {
            let action = change
            change = nil
            action?()
            return super.keyEquivalent
        }
        set { super.keyEquivalent = newValue }
    }
}

private final class NumberProbe: NSWindow {
    var reportedNumber: Int?
    override var windowNumber: Int { reportedNumber ?? super.windowNumber }
}
