// SPDX-FileCopyrightText: 2026 AppKitTesting contributors
// SPDX-License-Identifier: MPL-2.0

import AppKit
import AppKitTesting
import Testing

@MainActor
struct FocusedTypingTests {
    @Test(arguments: [1, 4])
    func aTripToAnotherPaneAndBackInsideOneEventEndsTheSequence(after phase: Int) throws {
        let root = NSView()
        let first = Pane(0)
        let next = Pane(1)
        root.addSubview(first)
        root.addSubview(next)
        let host = try AppKitHost(root)
        defer { host.close() }
        let element = try #require(try host.byRole(.textArea, name: "Pane").all().first)
        try element.focus()
        first.afterEvent = { [weak first, weak next] in
            guard first?.events.count == phase else { return }
            #expect(first?.window?.makeFirstResponder(next) == true)
            #expect(first?.window?.makeFirstResponder(first) == true)
        }
        expectFailure(.noFocus) { try element.typePrintableASCII("ab") }
        #expect(first.events == Array(["a+", "a-", "b+", "b-"].prefix(phase)))
        #expect(try element.isFocused)
        #expect(next.events.isEmpty)
    }

    @Test func disablingACustomTextAreaBlocksFurtherDelivery() throws {
        let pane = Pane(0)
        let host = try AppKitHost(pane)
        defer { host.close() }
        let element = try host.textArea("Pane")
        try element.focus()
        pane.afterEvent = { [weak pane] in pane?.setAccessibilityEnabled(false) }
        expectFailure(.disabled) { try element.typePrintableASCII("a") }
        #expect(pane.events == ["a+"])
        expectFailure(.disabled) { try element.verifyWindowDeclines(command: "f") { true } }
        #expect(pane.offers.isEmpty)
    }

    @Test func aMatchingButtonPreventsTheWindowProbe() throws {
        let pane = Pane(0)
        let button = NSButton(title: "Save", target: nil, action: nil)
        button.keyEquivalent = "s"
        button.keyEquivalentModifierMask = .command
        pane.addSubview(button)
        let host = try AppKitHost(pane)
        defer { host.close() }
        let element = try host.textArea("Pane")
        try element.focus()
        #expect(throws: PreparedWindow.Failure.invalidBinding) {
            try element.verifyWindowDeclines(command: "s") { true }
        }
        #expect(pane.offers.isEmpty)
    }

    @Test func theRefusalCheckCannotLoseIsolationEvenOnAnError() throws {
        let pane = Pane(0)
        let host = try AppKitHost(pane)
        defer { host.close() }
        let element = try host.textArea("Pane")
        try element.focus()
        expectFailure(.closed) {
            try element.verifyWindowDeclines(command: "f") {
                host.close()
                throw PreparedWindow.Failure.focusChanged
            }
        }
        #expect(pane.offers == ["f"])
    }

    @Test(arguments: [1, 2, 3, 4])
    func aSplitCannotStealEvenOneReleaseOrTheNextCharacter(after phase: Int) throws {
        let root = NSView()
        let first = Pane(0)
        let next = Pane(1)
        root.addSubview(first)
        root.addSubview(next)
        let host = try AppKitHost(root)
        defer { host.close() }
        let elements = try host.byRole(.textArea, name: "Pane").all()
        try #require(elements.count == 2)
        try elements[0].focus()
        first.afterEvent = { [weak first, weak next] in
            if first?.events.count == phase { first?.window?.makeFirstResponder(next) }
        }
        expectFailure(.noFocus) { try elements[0].typePrintableASCII("ab") }
        #expect(first.events == Array(["a+", "a-", "b+", "b-"].prefix(phase)))
        #expect(next.events.isEmpty)
        #expect(try elements[1].isFocused)
        expectFailure(.noFocus) { try elements[0].typePrintableASCII("x") }
        #expect(next.events.isEmpty)
    }

    @Test func anExistingFieldEditorCannotTakeTheRestOfTheInputToAnotherClient() throws {
        let root = NSView()
        let first = NSTextField(string: "")
        let second = NSTextField(string: "")
        first.setAccessibilityLabel("Original")
        second.setAccessibilityLabel("New")
        root.addSubview(first)
        root.addSubview(second)
        let host = try AppKitHost(root)
        defer { host.close() }
        let original = try host.byRole(.textField, name: "Original").exactlyOne()
        try original.focus()
        let editor = try #require(first.currentEditor())
        let swap = Swap(second)
        first.delegate = swap
        defer { first.delegate = nil }
        _ = withExtendedLifetime(swap) {
            expectFailure(.noFocus) { try original.typePrintableASCII("ab") }
        }
        #expect(second.currentEditor() === editor)
        #expect(first.stringValue == "a")
        #expect(second.stringValue.isEmpty)
    }

    @Test func pinnedTypingChecksTheWholeStringAndDoesNotRepairFocus() throws {
        let field = NSTextField(string: "")
        field.setAccessibilityLabel("Message")
        let host = try AppKitHost(field)
        defer { host.close() }
        let original = try host.byRole(.textField, name: "Message").exactlyOne()
        try original.focus()
        expectFailure(.unsupported) { try original.typePrintableASCII("a☀") }
        #expect(field.stringValue.isEmpty)
        try original.typePrintableASCII("aB!")
        #expect(field.stringValue == "aB!")
        field.setAccessibilityEnabled(false)
        expectFailure(.disabled) { try original.typePrintableASCII("c") }
        #expect(field.stringValue == "aB!")
        host.close()
        expectFailure(.closed) { try original.typePrintableASCII("") }
    }

    @Test func aFinalCallbackCannotLoseTheOriginalName() throws {
        let pane = Pane(0)
        let host = try AppKitHost(pane)
        defer { host.close() }
        let element = try host.byRole(.textArea, name: "Pane").exactlyOne()
        try element.focus()
        pane.afterEvent = { [weak pane] in
            if pane?.events.count == 2 { pane?.setAccessibilityLabel("Replacement") }
        }
        expectFailure(.stale) { try element.typePrintableASCII("a") }
        #expect(pane.events == ["a+", "a-"])
    }

    @Test(arguments: [true, false])
    func aWindowMayConsumeFindOrDeclineAfterChangingState(handled: Bool) throws {
        let pane = Pane(0)
        let host = try AppKitHost(pane)
        defer { host.close() }
        let element = try host.byRole(.textArea, name: "Pane").exactlyOne()
        try element.focus()
        pane.handle = handled
        expectFailure(.rejected) {
            try element.verifyWindowDeclines(command: "f") { handled }
        }
        #expect(pane.offers == ["f"])
        #expect(pane.events.isEmpty)
    }

    @Test func refusalNeedsTheSameFocusedPaneAfterTheEffectCheck() throws {
        let root = NSView()
        let first = Pane(0)
        let next = Pane(1)
        root.addSubview(first)
        root.addSubview(next)
        let host = try AppKitHost(root)
        defer { host.close() }
        let pane = try #require(try host.byRole(.textArea, name: "Pane").all().first)
        try pane.focus()
        for key: Character in ["!", "c", "V", "x"] {
            expectFailure(.unsupported) { try pane.verifyWindowDeclines(command: key) { true } }
        }
        #expect(first.offers.isEmpty)
        try pane.verifyWindowDeclines(command: "f") { first.offers == ["f"] }
        expectFailure(.noFocus) {
            try pane.verifyWindowDeclines(command: "O") { next.window?.makeFirstResponder(next) == true }
        }
        #expect(first.offers == ["f", "O"])
        #expect(first.events.isEmpty && next.events.isEmpty)
    }
}

private final class Swap: NSObject, NSTextFieldDelegate {
    let next: NSTextField
    init(_ next: NSTextField) { self.next = next }
    func controlTextDidChange(_ note: Notification) { next.selectText(nil) }
}

private final class Pane: NSView {
    var events: [String] = []
    var offers: [String] = []
    var handle = false
    var afterEvent: (() -> Void)?
    init(_ index: Int) {
        super.init(frame: NSRect(x: 150 * index, y: 20, width: 140, height: 100))
        setAccessibilityElement(true)
        setAccessibilityRole(.textArea)
        setAccessibilityLabel("Pane")
        setAccessibilityEnabled(true)
    }
    required init?(coder: NSCoder) { nil }
    override var acceptsFirstResponder: Bool { true }
    override func keyDown(with event: NSEvent) {
        events.append((event.characters ?? "?") + "+")
        afterEvent?()
    }
    override func keyUp(with event: NSEvent) {
        events.append((event.characters ?? "?") + "-")
        afterEvent?()
    }
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        offers.append(event.charactersIgnoringModifiers ?? "?")
        return handle
    }
}
