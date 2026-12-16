import AppKit
import AppKitTesting
import Testing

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
        let title = try host.byRole(.textField, name: "Title").exactlyOne()
        let body = try host.byRole(.textArea).exactlyOne()
        try #require(local.field.cell?.sendsActionOnEndEditing == false)
        local.field.target = remote
        expectFailure(.isolation) {
            switch destination {
            case .same: try search.focusForEditing()
            case .next: try title.focusForEditing(requiringCenterHit: true)
            case .custom: try body.requestFirstResponder()
            }
        }
        #expect(local.searches.isEmpty && remote.searches.isEmpty)
        #expect(local.field.currentEditor() === editor && editor.string == "abc")
        #expect(next.currentEditor() == nil)
        #expect(try search.hasFocusNow())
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
        expectFailure(.stale) { try search.focusForEditing() }
        #expect(local.duringSearchCheck == nil)
        #expect(local.searches.isEmpty && remote.searches.isEmpty)
        #expect(local.field.currentEditor()?.string == "abc")
        #expect(try search.hasFocusNow())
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
        let title = try host.byRole(.textField, name: "Title").exactlyOne()
        try title.focusForEditing()
        #expect(try title.hasFocusNow())
        #expect(local.field.currentEditor() == nil)
        #expect(local.searches == (whole ? [] : ["abc"]))
        try host.checkIsolation()
    }

    private final class DestinationView: NSView {
        override var acceptsFirstResponder: Bool { true }
    }
}
