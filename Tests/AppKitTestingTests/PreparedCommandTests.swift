// SPDX-FileCopyrightText: 2026 AppKitTesting contributors
// SPDX-License-Identifier: MPL-2.0

import AppKit
import AppKitTesting
import Testing

@MainActor
struct PreparedCommandTests {
    @Test func selectAllUsesTheOriginalBindingAndEditor() throws {
        let f = try FieldFixture()
        defer { f.close() }
        try f.panel.verifySelectAll(f.item, in: f.field)
        #expect(try f.field.textSelection.text == "🌙abc")
        #expect(f.item.target == nil && f.item.menu === f.edit)
        try f.panel.host.insertText("ok")
        #expect(f.input.stringValue == "ok")
    }

    @Test func competingBindingInAnotherSubmenuRejectsBeforeSelection() throws {
        let f = try FieldFixture()
        defer { f.close() }
        let sibling = NSMenu()
        f.root.addItem(withTitle: "Other", action: nil, keyEquivalent: "").submenu = sibling
        sibling.addItem(withTitle: "Other", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        #expect(throws: PreparedWindow.Failure.invalidBinding) {
            try f.panel.verifySelectAll(f.item, in: f.field)
        }
        #expect(f.editor.selectedRange().length == 0)
    }

    @Test func invalidSourceItemsNeverChangeTheSelection() throws {
        let f = try FieldFixture()
        defer { f.close() }
        func reject() {
            #expect(throws: PreparedWindow.Failure.invalidBinding) {
                try f.panel.verifySelectAll(f.item, in: f.field)
            }
            #expect(f.editor.selectedRange().length == 0)
        }
        f.item.keyEquivalent = "j"
        reject()
        f.item.keyEquivalent = "a"
        f.item.keyEquivalentModifierMask = [.command, .option]
        reject()
        f.item.keyEquivalentModifierMask = .command
        f.item.isEnabled = false
        reject()
        f.item.isEnabled = true
        f.item.target = f.editor
        reject()
        f.item.target = nil
        f.item.action = #selector(NSText.delete(_:))
        reject()
        f.item.action = #selector(NSText.selectAll(_:))
        f.root.items[0].isHidden = true
        reject()
    }

    @Test func changedFieldEditorClientIsRejected() throws {
        let f = try FieldFixture()
        defer { f.close() }
        let next = NSTextField(string: "other")
        f.window.contentView?.addSubview(next)
        next.selectText(nil)
        let editor = try #require(next.currentEditor() as? NSTextView)
        editor.setSelectedRange(NSRange(location: 0, length: 0))
        #expect(throws: AppKitTestError.self) {
            try f.panel.verifySelectAll(f.item, in: f.field)
        }
        #expect(editor.selectedRange().length == 0)
    }

    @Test func menuInspectionCannotChangeTheFieldEditorClient() throws {
        let f = try FieldFixture()
        defer { f.close() }
        let next = NSTextField(string: "other")
        f.window.contentView?.addSubview(next)
        let item = SwitchingItem(
            title: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        f.edit.removeItem(f.item)
        f.edit.addItem(item)
        item.onRead = {
            next.selectText(nil)
            next.currentEditor()?.selectedRange = NSRange(location: 0, length: 0)
        }
        #expect(throws: AppKitTestError.self) {
            try f.panel.verifySelectAll(item, in: f.field)
        }
        #expect(next.currentEditor()?.selectedRange.length == 0)
    }

    @Test func menuInspectionCannotSupplyTheExpectedSelection() throws {
        let f = try FieldFixture()
        defer { f.close() }
        let item = SwitchingItem(
            title: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        f.edit.removeItem(f.item)
        f.edit.addItem(item)
        item.onRead = {
            f.editor.setSelectedRange(NSRange(location: 0, length: f.editor.string.utf16.count))
        }
        #expect(throws: AppKitTestError.self) {
            try f.panel.verifySelectAll(item, in: f.field)
        }
    }

    @Test func aSelectionMustBeObservable() throws {
        let f = try FieldFixture()
        defer { f.close() }
        try f.field.selectAllText()
        #expect(throws: AppKitTestError.self) { try f.panel.verifySelectAll(f.item, in: f.field) }
    }
}

private final class SwitchingItem: NSMenuItem {
    var onRead: (@MainActor @Sendable () -> Void)?
    override var keyEquivalent: String {
        get {
            let callback = onRead
            onRead = nil
            MainActor.assumeIsolated { callback?() }
            return super.keyEquivalent
        }
        set { super.keyEquivalent = newValue }
    }
}

@MainActor
private final class FieldFixture {
    let window = testWindow()
    let panel: PreparedWindow
    let input = NSSearchField(string: "🌙abc")
    let field: Element
    let editor: NSTextView
    let root = NSMenu()
    let edit = NSMenu(title: "Edit")
    let item: NSMenuItem

    init() throws {
        item = edit.addItem(
            withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        root.addItem(withTitle: "Edit", action: nil, keyEquivalent: "").submenu = edit
        input.setAccessibilityLabel("Find")
        input.frame = NSRect(x: 12, y: 10, width: 200, height: 26)
        window.contentView?.addSubview(input)
        panel = try PreparedWindow(window)
        field = try panel.host.searchField("Find")
        try field.focus()
        editor = try #require(input.currentEditor() as? NSTextView)
        editor.setSelectedRange(NSRange(location: 2, length: 0))
    }

    func close() {
        panel.host.close()
        window.close()
    }
}

@MainActor
private func testWindow() -> NSWindow {
    let window = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 300, height: 100), styleMask: .titled, backing: .buffered,
        defer: false)
    window.isReleasedWhenClosed = false
    return window
}

@MainActor
struct PreparedAlertTests {
    @Test func requestRecordsEscapeAndCompletesExactlyOnce() throws {
        let f = try AlertFixture()
        defer { f.close() }
        let request = try f.capture()
        #expect(request.escapeResponse == .alertSecondButtonReturn)
        #expect(request.buttons.map(\.title) == ["Continue", "Cancel"])
        #expect(request.buttons[1].isDefault)
        #expect(f.responses.isEmpty)
        try request.respond(at: 1)
        #expect(throws: AppKitTestError.self) { try request.respond(at: 0) }
        #expect(f.responses == [.alertSecondButtonReturn])
    }

    @Test func cannotAnswerAStaleOrDisabledButton() throws {
        let f = try AlertFixture()
        defer { f.close() }
        let request = try f.capture()
        f.alert.buttons[0].isEnabled = false
        #expect(throws: AppKitTestError.self) { try request.respond(at: 0) }
        #expect(f.responses.isEmpty)
    }

    @Test func wrongOwnerAndClosedHostAreRejected() throws {
        let f = try AlertFixture()
        defer { f.close() }
        let other = testWindow()
        defer { other.close() }
        #expect(throws: AppKitTestError.self) { _ = try f.capture(owner: other) }
        let request = try f.capture()
        f.panel.host.close()
        #expect(throws: AppKitTestError.self) { try request.respond(at: 1) }
        #expect(f.responses.isEmpty)
    }

    @Test func closingABorrowedOwnerInvalidatesPendingRequests() throws {
        let f = try AlertFixture()
        defer { f.panel.host.close() }
        let request = try f.capture()
        f.window.close()
        #expect(throws: AppKitTestError.self) { try request.respond(at: 0) }
        #expect(f.responses.isEmpty)
    }

    @Test func invalidIndicesAndOriginallyDisabledButtonsNeverRespond() throws {
        let f = try AlertFixture()
        defer { f.close() }
        f.alert.buttons[0].isEnabled = false
        for index in [-1, 0, 2] {
            let request = try f.capture()
            #expect(throws: AppKitTestError.self) { try request.respond(at: index) }
            #expect(throws: AppKitTestError.self) { try request.respond(at: 1) }
        }
        #expect(f.responses.isEmpty)
    }

    @Test func layoutCannotCloseTheOwnerBeforeCapture() throws {
        let f = try AlertFixture()
        defer { f.panel.host.close() }
        let alert = ChangingAlert()
        alert.addButton(withTitle: "Continue")
        alert.onLayout = { f.window.close() }
        #expect(throws: AppKitTestError.self) {
            _ = try f.panel.captureAlert(
                alert, for: f.window, escapeResponse: .alertFirstButtonReturn
            ) { f.responses.append($0) }
        }
        #expect(alert.onLayout == nil)
        #expect(f.responses.isEmpty)
    }

    @Test func readingTheMessageCannotDisableTheSelectedButton() throws {
        let f = try AlertFixture()
        defer { f.close() }
        let alert = ChangingAlert()
        let button = alert.addButton(withTitle: "Continue")
        let request = try f.panel.captureAlert(
            alert, for: f.window, escapeResponse: .alertFirstButtonReturn
        ) { f.responses.append($0) }
        alert.onText = { button.isEnabled = false }
        #expect(throws: AppKitTestError.self) { try request.respond(at: 0) }
        #expect(!button.isEnabled)
        #expect(f.responses.isEmpty)
    }

    @Test func changedAlertMessageInvalidatesTheDecision() throws {
        let f = try AlertFixture()
        defer { f.close() }
        let request = try f.capture()
        f.alert.messageText = "New decision"
        #expect(throws: AppKitTestError.self) { try request.respond(at: 1) }
        #expect(f.responses.isEmpty)
    }

    @Test func callbackCannotReenterOrReplaceOwnerSilently() throws {
        let f = try AlertFixture()
        defer { f.close() }
        var request: PreparedWindow.AlertRequest?
        var calls = 0
        request = try f.panel.captureAlert(f.alert, for: f.window, escapeResponse: .alertSecondButtonReturn) {
            _ in
            calls += 1
            if calls == 1 {
                #expect(throws: AppKitTestError.self) { try request?.respond(at: 0) }
                f.window.contentView = NSView()
            }
        }
        #expect(throws: AppKitTestError.self) { try request?.respond(at: 1) }
        #expect(calls == 1)
        request = nil
    }
}

@MainActor
private final class AlertFixture {
    let window = testWindow()
    let panel: PreparedWindow
    let alert = NSAlert()
    var responses: [NSApplication.ModalResponse] = []

    init() throws {
        panel = try PreparedWindow(window)
        alert.messageText = "Continue?"
        alert.addButton(withTitle: "Continue").keyEquivalent = ""
        alert.addButton(withTitle: "Cancel").keyEquivalent = "\r"
    }

    func capture(owner: NSWindow? = nil) throws -> PreparedWindow.AlertRequest {
        try panel.captureAlert(alert, for: owner ?? window, escapeResponse: .alertSecondButtonReturn) {
            [weak self] in
            self?.responses.append($0)
        }
    }

    func close() {
        panel.host.close()
        window.close()
    }
}

@MainActor
private final class ChangingAlert: NSAlert {
    var onLayout: (() -> Void)?
    var onText: (() -> Void)?

    override func layout() {
        super.layout()
        let callback = onLayout
        onLayout = nil
        callback?()
    }

    override var informativeText: String {
        get {
            let callback = onText
            onText = nil
            callback?()
            return super.informativeText
        }
        set { super.informativeText = newValue }
    }
}
