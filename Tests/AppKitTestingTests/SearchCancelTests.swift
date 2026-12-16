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
        #expect(try search.hasFocusNow())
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
        #expect(try search.hasFocusNow())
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
        #expect(try search.hasFocusNow())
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
        #expect(try search.hasFocusNow())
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
        try host.typePrintableASCII("d")
        expectFailure(.unsupported) { _ = try host.performKeyEquivalent(.escape) }
        button.target = nil
        expectFailure(.unsupported) { _ = try host.performKeyEquivalent(.escape) }
        #expect(local.field.currentEditor()?.string == "abcd")
        #expect(try search.hasFocusNow())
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
        #expect(try search.hasFocusNow())
        try host.checkIsolation()
    }
}

final class SearchReceiver: NSView {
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
        let result = try host.byRole(.textField, name: "Find", subrole: .searchField).exactlyOne()
        try result.focusForEditing()
        try host.typePrintableASCII("abc")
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
