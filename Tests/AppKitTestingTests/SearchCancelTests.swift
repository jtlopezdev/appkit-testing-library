import AppKit
import AppKitTesting
import Testing

@MainActor
struct SearchCancelTests {
    @Test func escapeCannotSendTheCancelActionToAnotherWindow() throws {
        let local = SearchReceiver()
        let remote = SearchReceiver()
        let host = try AppKitHost(local)
        let other = try AppKitHost(remote)
        defer {
            local.field.action = nil
            host.close()
            other.close()
        }
        let search = try local.begin(in: host)
        let cancel = try local.cancelButton()
        cancel.target = remote
        cancel.action = #selector(SearchReceiver.cancel)
        let editor = try #require(local.field.currentEditor())
        expectFailure(.isolation) { try host.pressKey(.escape) }
        #expect(remote.cancels == 0)
        #expect(local.searches.isEmpty)
        #expect(local.field.currentEditor() === editor)
        #expect(editor.string == "abc")
        #expect(try search.hasFocus())
        try host.checkIsolation()
        try other.checkIsolation()
    }

    @Test func aLocalCancelButtonKeepsItsNativeEffectAndDoesNotTriggerAFallback() throws {
        let local = SearchReceiver()
        let host = try AppKitHost(local)
        defer {
            local.field.action = nil
            host.close()
        }
        let search = try local.begin(in: host)
        let cancel = try local.cancelButton()
        cancel.target = local
        cancel.action = #selector(SearchReceiver.cancel)
        try host.pressKey(.escape)
        #expect(local.cancels == 1)
        #expect(local.searches.isEmpty)
        #expect(local.field.stringValue == "abc")
        #expect(try search.hasFocus())
        try host.checkIsolation()
    }

    @Test func theFieldTargetCannotReplaceTheCancelRouteDuringValidation() throws {
        let local = SearchReceiver()
        let remote = SearchReceiver()
        let host = try AppKitHost(local)
        let other = try AppKitHost(remote)
        defer {
            local.field.action = nil
            host.close()
            other.close()
        }
        let search = try local.begin(in: host)
        let cancel = try local.cancelButton()
        cancel.target = local
        cancel.action = #selector(SearchReceiver.cancel)
        local.duringSearchCheck = { cancel.target = remote }
        expectFailure(.stale) { try host.pressKey(.escape) }
        #expect(cancel.target === remote)
        #expect(remote.cancels == 0)
        #expect(local.cancels == 0)
        #expect(local.searches.isEmpty)
        #expect(local.field.stringValue == "abc")
        #expect(try search.hasFocus())
        try host.checkIsolation()
        try other.checkIsolation()
    }

    @Test func replacingTheButtonWithTheSameBindingStillStopsEscape() throws {
        let local = SearchReceiver()
        let host = try AppKitHost(local)
        defer {
            local.field.action = nil
            host.close()
        }
        let search = try local.begin(in: host)
        let cell = try #require(local.field.cell as? NSSearchFieldCell)
        let button = try local.cancelButton()
        button.target = local
        button.action = #selector(SearchReceiver.cancel)
        let replacement = try #require(button.copy() as? NSButtonCell)
        local.duringSearchCheck = { cell.cancelButtonCell = replacement }
        expectFailure(.stale) { try host.pressKey(.escape) }
        #expect(cell.cancelButtonCell !== button)
        #expect(local.cancels == 0)
        #expect(local.searches.isEmpty)
        #expect(local.field.stringValue == "abc")
        #expect(try search.hasFocus())
        try host.checkIsolation()
    }

    @Test func anUnroutableCancelActionAffectsEscapeOnly() throws {
        let local = SearchReceiver()
        let host = try AppKitHost(local)
        defer {
            local.field.action = nil
            host.close()
        }
        let search = try local.begin(in: host)
        let button = try local.cancelButton()
        let unhandled = NSObject()
        button.target = unhandled
        button.action = #selector(SearchReceiver.cancel)
        defer {
            button.action = nil
            withExtendedLifetime(unhandled) {}
        }
        try host.typeText("d")
        expectFailure(.unsupported) { _ = try host.performKeyEquivalent(.escape) }
        button.target = nil
        expectFailure(.unsupported) { _ = try host.performKeyEquivalent(.escape) }
        #expect(local.field.currentEditor()?.string == "abcd")
        #expect(try search.hasFocus())
        #expect(local.cancels == 0)
        #expect(local.searches.isEmpty)
        try host.checkIsolation()
    }

    @Test func stockSearchCancellationReceivesOneKeyDownAndRelease() throws {
        let local = SearchReceiver()
        let host = try AppKitHost(local)
        let owner = EditorOwner()
        local.window?.delegate = owner
        defer {
            local.window?.delegate = nil
            local.field.action = nil
            host.close()
        }
        let search = try local.begin(in: host)
        try #require(local.field.currentEditor() === owner.editor)
        owner.editor.events = []
        try host.pressKey(.escape)
        #expect(owner.editor.events.map(\.type) == [.keyDown, .keyUp])
        #expect(owner.editor.events.map(\.keyCode) == [53, 53])
        #expect(local.field.stringValue == "")
        #expect(!local.searches.isEmpty)
        #expect(local.searches.allSatisfy { $0.isEmpty })
        print("MEASURE  One Escape key-down and release, \(local.searches.count) search actions")
        #expect(try search.hasFocus())
        try host.checkIsolation()
    }
}

@MainActor
struct SearchFocusTests {
    enum Destination: CaseIterable { case same, next, custom }

    @Test(arguments: Destination.allCases, [false, true])
    func focusCannotFlushAnIncrementalSearchToAnotherWindow(
        _ destination: Destination, immediate: Bool
    ) throws {
        let local = SearchReceiver()
        let remote = SearchReceiver()
        let host = try AppKitHost(local)
        let other = try AppKitHost(remote)
        defer {
            host.close()
            other.close()
        }
        let next = NSTextField(frame: NSRect(x: 20, y: 100, width: 210, height: 24))
        next.setAccessibilityLabel("Title")
        let area = DestinationView(frame: NSRect(x: 20, y: 170, width: 210, height: 100))
        area.setAccessibilityElement(true)
        area.setAccessibilityRole(.textArea)
        local.addSubview(next)
        local.addSubview(area)
        local.field.sendsSearchStringImmediately = immediate
        local.field.cell?.sendsActionOnEndEditing = false
        let search = try local.begin(in: host, whole: false)
        let editor = try #require(local.field.currentEditor())
        let title = try host.getByRole(.textField, name: "Title")
        let body = try host.getByRole(.textArea)
        try #require(local.field.cell?.sendsActionOnEndEditing == false)
        local.field.target = remote
        expectFailure(.isolation) {
            switch destination {
            case .same: try search.focus()
            case .next: try title.focus(requiringCenterHit: true)
            case .custom: try body.requestFirstResponder()
            }
        }
        #expect(local.searches.isEmpty && remote.searches.isEmpty)
        #expect(local.field.currentEditor() === editor && editor.string == "abc")
        #expect(next.currentEditor() == nil)
        #expect(try search.hasFocus())
        try host.checkIsolation()
        try other.checkIsolation()
    }

    @Test(arguments: [false, true])
    func incrementalSearchRevalidatesTheTargetAndSearchMode(changeMode: Bool) throws {
        let local = SearchReceiver()
        let remote = SearchReceiver()
        let host = try AppKitHost(local)
        let other = try AppKitHost(remote)
        defer {
            host.close()
            other.close()
        }
        local.field.cell?.sendsActionOnEndEditing = false
        let search = try local.begin(in: host, whole: false)
        local.duringSearchCheck = {
            if changeMode {
                local.field.sendsWholeSearchString = true
            } else {
                local.field.target = remote
            }
        }
        expectFailure(.stale) { try search.focus() }
        #expect(local.duringSearchCheck == nil)
        #expect(local.searches.isEmpty && remote.searches.isEmpty)
        #expect(local.field.currentEditor()?.string == "abc")
        #expect(try search.hasFocus())
        try host.checkIsolation()
        try other.checkIsolation()
    }

    @Test(arguments: [false, true])
    func endEditingKeepsTheNativeSearchPolicy(whole: Bool) throws {
        let local = SearchReceiver()
        let host = try AppKitHost(local)
        defer { host.close() }
        let next = NSTextField(frame: NSRect(x: 20, y: 100, width: 210, height: 24))
        next.setAccessibilityLabel("Title")
        local.addSubview(next)
        local.field.cell?.sendsActionOnEndEditing = false
        _ = try local.begin(in: host, whole: whole)
        let title = try host.getByRole(.textField, name: "Title")
        try title.focus()
        #expect(try title.hasFocus())
        #expect(local.field.currentEditor() == nil)
        #expect(local.searches == (whole ? [] : ["abc"]))
        try host.checkIsolation()
    }

    private final class DestinationView: NSView {
        override var acceptsFirstResponder: Bool { true }
    }
}

private final class SearchReceiver: NSView {
    let field = NSSearchField(frame: NSRect(x: 20, y: 40, width: 220, height: 28))
    var searches: [String] = []
    var cancels = 0
    var duringSearchCheck: (() -> Void)?

    func begin(in host: AppKitHost, whole: Bool = true) throws -> Element {
        field.setAccessibilityLabel("Find")
        field.target = self
        field.action = #selector(search)
        field.sendsWholeSearchString = whole
        addSubview(field)
        let result = try host.getByRole(.textField, name: "Find", subrole: .searchField)
        try result.focus()
        try host.typeText("abc")
        try #require(field.currentEditor()?.string == "abc")
        try #require(searches.isEmpty)
        return result
    }

    func cancelButton() throws -> NSButtonCell {
        try #require((field.cell as? NSSearchFieldCell)?.cancelButtonCell)
    }

    @objc func search(_ sender: NSSearchField) { searches.append(sender.stringValue) }
    @objc func cancel(_ sender: Any) { cancels += 1 }

    nonisolated override func responds(to selector: Selector!) -> Bool {
        if selector == #selector(search) {
            MainActor.assumeIsolated {
                let change = duringSearchCheck
                duringSearchCheck = nil
                change?()
            }
        }
        return super.responds(to: selector)
    }
}

@MainActor
private final class EditorOwner: NSObject, NSWindowDelegate {
    let editor = SearchEditor()

    func windowWillReturnFieldEditor(_ sender: NSWindow, to client: Any?) -> Any? {
        editor.isFieldEditor = true
        return editor
    }

    final class SearchEditor: NSTextView {
        var events: [NSEvent] = []

        override func keyDown(with event: NSEvent) {
            events.append(event)
            super.keyDown(with: event)
        }

        override func keyUp(with event: NSEvent) {
            events.append(event)
            super.keyUp(with: event)
        }
    }
}
