// SPDX-FileCopyrightText: 2026 AppKitTesting contributors
// SPDX-License-Identifier: MIT-0

import AppKit
import AppKitTesting
import Testing

@Test @MainActor
func aNestedEditCanFinishBeforeTheFirstSuggestionReturns() throws {
    let editor = Suggestions()
    let host = try AppKitHost(editor)
    defer { host.close() }
    let replies = try ReplyQueue<String, String>(in: host)
    let tag = try host.byRole(.textField, name: "Tag").exactlyOne()
    try tag.focus()
    let watch = try tag.watchFocus { editor.document }
    editor.lookup = { query, apply in
        replies.capture(query) { suggestion in
            if query == "a" {
                #expect(throws: Never.self) { try tag.typePrintableASCII("b") }
                #expect(replies.returnOrder == [1])
            } else {
                #expect(replies.activeIndices == [0, 1])
            }
            apply(suggestion)
        }
        if query == "ab" {
            #expect(throws: Never.self) { try replies.respond(to: 1, with: "About") }
        }
    }
    defer { editor.lookup = nil }
    try tag.typePrintableASCII("a")
    try replies.respond(to: 0, with: "Archive")
    try watch.verify()
    #expect(replies.requests == ["a", "ab"])
    #expect(replies.deliveryOrder == [0, 1])
    #expect(replies.returnOrder == [1, 0] && replies.activeIndices.isEmpty)
    #expect(editor.document.writes == ["About"])
    #expect(try host.staticText("About").atLookup.value == "About")
}

@Test @MainActor
func theSameQueryOnAnotherDocumentNeedsItsOwnReply() throws {
    let editor = Suggestions()
    let host = try AppKitHost(editor)
    defer { host.close() }
    let replies = try ReplyQueue<String, String>(in: host)
    editor.lookup = replies.capture
    let tag = try host.byRole(.textField, name: "Tag").exactlyOne()
    try tag.focus()
    let first = editor.document
    let original = try tag.watchFocus { editor.document }
    try tag.typePrintableASCII("a")
    try host.button("Next document").press()
    #expect(try tag.isFocused)
    #expect(first !== editor.document)
    let error = #expect(throws: AppKitTestError.self) { try original.verify() }
    #expect(error?.reason == .stale)
    let current = try tag.watchFocus { editor.document }
    #expect(replies.requests == ["a", "a"])
    try replies.respond(to: 1, with: "AppKit")
    let accepted = try current.read { editor.document.writes }
    #expect(accepted == ["AppKit"])
    try replies.respond(to: 0, with: "Archive")
    let displayed = try current.read { try host.staticText("AppKit").atLookup.value }
    #expect(replies.deliveryOrder == [1, 0])
    #expect(first.writes.isEmpty)
    #expect(editor.document.writes == ["AppKit"])
    #expect(displayed == "AppKit")
}

@Test(arguments: [[0, 1, 2], [0, 2, 1], [1, 0, 2], [1, 2, 0], [2, 0, 1], [2, 1, 0]])
@MainActor
func returningToTheSameQueryDoesNotReviveTheFirstRequest(order: [Int]) throws {
    let editor = Suggestions()
    let host = try AppKitHost(editor)
    defer { host.close() }
    let replies = try ReplyQueue<String, String>(in: host)
    editor.lookup = replies.capture
    let tag = try host.byRole(.textField, name: "Tag").exactlyOne()
    try tag.focus()
    let focus = try tag.watchFocus { editor.document }
    try tag.typePrintableASCII("ab")
    try host.pressKey(.delete)
    try #require(replies.requests == ["a", "ab", "a"])
    var expected: [String] = []
    for index in order {
        try replies.respond(to: index, with: ["Archive", "About", "AppKit"][index])
        if index == 2 { expected.append("AppKit") }
        try focus.verify()
        #expect(editor.document.writes == expected)
        let name = expected.last ?? "Searching"
        #expect(try host.staticText(name).atLookup.value == name)
    }
    #expect(replies.deliveryOrder == order)
    #expect(replies.pendingIndices.isEmpty)
}

private final class Suggestions: NSView, NSTextFieldDelegate {
    @MainActor final class Document {
        var writes: [String] = []
        var revision = 0
    }

    private let field = NSTextField(string: "")
    private let status = NSTextField(labelWithString: "Searching")
    private(set) var document = Document()
    var lookup: (@MainActor (String, @escaping @MainActor (String) -> Void) -> Void)?

    init() {
        super.init(frame: NSRect(x: 0, y: 0, width: 400, height: 160))
        field.delegate = self
        field.setAccessibilityLabel("Tag")
        field.frame = NSRect(x: 20, y: 90, width: 150, height: 26)
        let next = NSButton(title: "Next document", target: self, action: #selector(changeDocument))
        next.frame = NSRect(x: 190, y: 90, width: 170, height: 32)
        status.frame = NSRect(x: 20, y: 40, width: 300, height: 24)
        addSubview(field)
        addSubview(next)
        addSubview(status)
    }

    required init?(coder: NSCoder) { nil }

    @objc private func changeDocument() {
        document = Document()
        requestSuggestions()
    }

    func controlTextDidChange(_ notification: Notification) { requestSuggestions() }

    private func requestSuggestions() {
        status.stringValue = "Searching"
        document.revision += 1
        let revision = document.revision
        lookup?(field.stringValue) { [weak self, weak document] value in
            guard let self, let document, self.document === document, document.revision == revision else {
                return
            }
            document.writes.append(value)
            self.status.stringValue = value
        }
    }
}
