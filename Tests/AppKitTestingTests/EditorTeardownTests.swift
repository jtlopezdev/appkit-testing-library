import AppKit
import AppKitTesting
import Testing

@MainActor
struct EditorTeardownTests {
    enum Kind: CaseIterable { case field, search, combo }

    @Test(arguments: Kind.allCases, [false, true])
    func closingCannotSendAPendingEndEditToAnyWindow(_ kind: Kind, remote: Bool) throws {
        let local = Receiver()
        let other = Receiver()
        let host = try AppKitHost(local)
        let second = try AppKitHost(other)
        defer {
            host.close()
            second.close()
        }
        let field: NSTextField
        switch kind {
        case .field: field = NSTextField()
        case .search:
            let search = NSSearchField()
            search.sendsWholeSearchString = true
            field = search
        case .combo: field = NSComboBox()
        }
        local.install(field)
        if kind == .combo {
            try #require(field.window?.makeFirstResponder(field) == true)
        } else {
            try host.byRole(.textField, name: "Title").exactlyOne().focusForEditing()
        }
        try host.typePrintableASCII("draft")
        try #require(field.currentEditor()?.string == "draft")
        try #require(local.actions.isEmpty && local.ends == 0)
        if remote {
            field.target = other
            expectFailure(.isolation) { try host.pressKey(.tab) }
            try #require(field.currentEditor()?.string == "draft")
        }
        try host.checkIsolation()
        host.close()
        host.close()
        #expect(local.actions.isEmpty && other.actions.isEmpty)
        #expect(local.ends == 0)
        #expect(field.window == nil && field.currentEditor() == nil)
        #expect(field.stringValue == "seed")
        #expect(field.cell?.sendsActionOnEndEditing == true)
        #expect(field.target === (remote ? other : local))
        expectFailure(.closed) { try host.checkIsolation() }
        try second.checkIsolation()
    }

    @Test func releaseOfAnOwnedHostDoesNotCommitAPendingEdit() throws {
        let root = Receiver()
        let field = NSTextField()
        root.install(field)
        func edit() throws {
            let controller = NSViewController()
            controller.view = root
            let host = try AppKitHost(controller)
            try host.byRole(.textField, name: "Title").exactlyOne().focusForEditing()
            try host.typePrintableASCII("draft")
            try #require(field.currentEditor()?.string == "draft")
            try host.checkIsolation()
        }
        try edit()
        #expect(root.window == nil && field.currentEditor() == nil)
        #expect(root.actions.isEmpty && root.ends == 0)
        #expect(field.stringValue == "seed")
    }

    @Test(arguments: [false, true])
    func closingDoesNotCreateABindingUpdate(_ continuous: Bool) throws {
        let root = Receiver()
        let field = NSTextField()
        root.install(field)
        field.bind(
            .value, to: root, withKeyPath: #keyPath(Receiver.bound),
            options: [.continuouslyUpdatesValue: continuous])
        defer { field.unbind(.value) }
        let host = try AppKitHost(root)
        defer { host.close() }
        try host.byRole(.textField, name: "Title").exactlyOne().focusForEditing()
        try host.typePrintableASCII("draft")
        let expected = continuous ? "draft" : "seed"
        try #require(root.bound == expected)
        try host.checkIsolation()
        host.close()
        #expect(root.bound == expected)
        #expect(root.actions.isEmpty && root.ends == 0)
    }

    @Test func tabCommitsTheFirstEditAndClosingDiscardsOnlyTheSecond() throws {
        let root = Receiver()
        let field = NSTextField()
        let next = NSTextField()
        root.install(field)
        root.install(next, below: true)
        field.nextKeyView = next
        next.nextKeyView = field
        let host = try AppKitHost(root)
        defer { host.close() }
        try host.byRole(.textField, name: "Title").exactlyOne().focusForEditing()
        try host.typePrintableASCII("ready")
        try host.pressKey(.tab)
        try #require(root.actions == ["ready"] && root.ends == 1)
        try #require(try host.byRole(.textField, name: "Notes").exactlyOne().hasFocusNow())
        try host.typePrintableASCII("pending")
        try #require(next.currentEditor()?.string == "pending")
        try host.checkIsolation()
        host.close()
        #expect(root.actions == ["ready"] && root.ends == 1)
        #expect(field.stringValue == "ready" && next.stringValue == "seed")
    }

    @Test func aFieldThatRefusesCancellationStillCannotSendOnTeardown() throws {
        let root = Receiver()
        let other = Receiver()
        let host = try AppKitHost(root)
        let second = try AppKitHost(other)
        defer {
            host.close()
            second.close()
        }
        let field = RefusingField()
        root.install(field)
        try host.byRole(.textField, name: "Title").exactlyOne().focusForEditing()
        try host.typePrintableASCII("draft")
        field.target = other
        try host.checkIsolation()
        host.close()
        #expect(field.abortRequests == 1)
        #expect(root.actions.isEmpty && other.actions.isEmpty)
        #expect(field.target === other)
        #expect(field.cell?.sendsActionOnEndEditing == true)
        #expect(field.window == nil)
        try second.checkIsolation()
    }

    @Test(arguments: [false, true], [false, true])
    func closingAnIncrementalSearchCannotFlushItsQueryToAnotherWindow(
        immediate: Bool, refusesCancellation: Bool
    ) async throws {
        let root = Receiver()
        let other = Receiver()
        let host = try AppKitHost(root)
        let second = try AppKitHost(other)
        defer {
            host.close()
            second.close()
        }
        // Let existing main-queue work run before starting the entire edit.
        // A task yield alone still left the native callback waiting over 39 s
        // under Thread Sanitizer. Keep the edit and teardown uninterrupted.
        await withCheckedContinuation { continuation in
            DispatchQueue.main.async { continuation.resume() }
        }
        let field = refusesCancellation ? RefusingSearchField() : NSSearchField()
        let control = NSSearchField()
        root.install(field)
        other.install(control)
        for search in [field, control] {
            search.cell?.sendsActionOnEndEditing = false
            search.sendsWholeSearchString = false
            search.sendsSearchStringImmediately = immediate
        }
        let action = try #require(field.action)
        try host.byRole(.textField, name: "Title").exactlyOne().focusForEditing()
        try host.typePrintableASCII("q")
        try #require(root.actions.isEmpty)
        field.target = other
        try host.checkIsolation()
        host.close()
        #expect(other.actions.isEmpty)
        #expect(field.action == action && field.target === other)
        #expect(field.cell?.sendsActionOnEndEditing == false)

        // Leave the second editor open until its own native search arrives.
        // Its action proves native delivery was possible in this run.
        try second.byRole(.textField, name: "Title").exactlyOne().focusForEditing()
        try second.typePrintableASCII("z")
        // This control checks delivery independently of latency. All four cases timed out at 30 s
        // under default scheduling on Swift 6.2, even with focus intact. Surface
        // late observations and allow the native action to arrive without retyping.
        let started = ContinuousClock.now
        try await second.waitUntil("control search", timeout: .seconds(120)) { other.actions.contains("z") }
        let elapsed = ContinuousClock.now - started
        if elapsed > .seconds(30) {
            print("MEASURE  Control search observed after \(elapsed) under this schedule.")
        }
        #expect(other.actions == ["z"])
        #expect(root.actions.isEmpty)
        try second.checkIsolation()
    }

    @Test func aRemountedFieldCanCommitThroughItsOriginalAction() throws {
        let root = Receiver()
        let field = NSTextField()
        let notes = NSTextField()
        root.install(field)
        root.install(notes, below: true)
        let first = try AppKitHost(root)
        defer { first.close() }
        try first.byRole(.textField, name: "Title").exactlyOne().focusForEditing()
        try first.typePrintableASCII("pending")
        try first.checkIsolation()
        first.close()
        try #require(root.actions.isEmpty)

        let second = try AppKitHost(root)
        defer { second.close() }
        let title = try second.byRole(.textField, name: "Title").exactlyOne()
        #expect(title.atLookup.value == "seed")
        try title.focusForEditing()
        try second.typePrintableASCII("ready")
        try second.byRole(.textField, name: "Notes").exactlyOne().focusForEditing()
        #expect(root.actions == ["ready"] && root.ends == 1)
        try second.checkIsolation()
    }

    @Test func cleanupCannotOverwriteAnActionInstalledByTheFixture() throws {
        let root = Receiver()
        let field = RebindingField()
        root.install(field)
        let host = try AppKitHost(root)
        defer { host.close() }
        try host.byRole(.textField, name: "Title").exactlyOne().focusForEditing()
        try host.typePrintableASCII("pending")
        try host.checkIsolation()
        host.close()
        #expect(field.action == #selector(Receiver.alternate))
        #expect(field.target === root)
        #expect(root.actions.isEmpty)
    }

    @Test func closingABorrowedHostLeavesItsPendingEditorToTheCaller() throws {
        let window = makeWindow()
        let root = Receiver()
        let field = NSTextField()
        root.install(field)
        window.contentView = root
        let host = try AppKitHost(window: window)
        defer {
            host.close()
            _ = field.abortEditing()
            window.close()
        }
        try host.byRole(.textField, name: "Title").exactlyOne().focusForEditing()
        try host.typePrintableASCII("draft")
        let editor = try #require(field.currentEditor())
        try host.checkIsolation()
        host.close()
        #expect(field.currentEditor() === editor && window.firstResponder === editor)
        #expect(editor.string == "draft")
        #expect(root.actions.isEmpty && root.ends == 0)
        #expect(field.cell?.sendsActionOnEndEditing == true)
        #expect(!window.isVisible && !window.isKeyWindow && !window.isMainWindow)
    }
}

private final class Receiver: NSView, NSTextFieldDelegate {
    var actions: [String] = []
    var ends = 0
    @objc dynamic var bound = "seed"

    func install(_ field: NSTextField, below: Bool = false) {
        field.frame = NSRect(x: 20, y: below ? 20 : 70, width: 240, height: 26)
        field.stringValue = "seed"
        field.setAccessibilityLabel(below ? "Notes" : "Title")
        field.cell?.sendsActionOnEndEditing = true
        field.delegate = self
        field.target = self
        field.action = #selector(commit)
        addSubview(field)
    }

    @objc func commit(_ sender: NSTextField) { actions.append(sender.stringValue) }
    @objc func alternate(_ sender: NSTextField) { actions.append("alternate") }
    func controlTextDidEndEditing(_ obj: Notification) { ends += 1 }
}

private final class RefusingField: NSTextField {
    var abortRequests = 0
    override func abortEditing() -> Bool {
        abortRequests += 1
        return false
    }
}

private final class RefusingSearchField: NSSearchField {
    override func abortEditing() -> Bool { false }
}

private final class RebindingField: NSTextField {
    override func abortEditing() -> Bool {
        let result = super.abortEditing()
        action = #selector(Receiver.alternate)
        return result
    }
}
