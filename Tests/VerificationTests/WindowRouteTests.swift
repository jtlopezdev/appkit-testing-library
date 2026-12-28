// SPDX-FileCopyrightText: 2026 AppKitTesting contributors
// SPDX-License-Identifier: MPL-2.0

import AppKit
import AppKitTesting
import Testing

@MainActor
struct WindowRouteTests {
    @Test func incrementingTheCounterBeforeDecliningIsNotAnInterception() throws {
        _ = NSApplication.shared
        let window = DecliningWindow(
            contentRect: NSRect(x: 0, y: 0, width: 320, height: 120), styleMask: .titled,
            backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let field = NSTextField(string: "")
        field.setAccessibilityLabel("Sender")
        window.contentView?.addSubview(field)
        let host = try AppKitHost(window: window)
        defer { host.close() }
        let original = try host.byRole(.textField, name: "Sender").exactlyOne()
        try original.focus()
        try original.typePrintableASCII("q")
        #expect(throws: Discrepancy.self) {
            try HiddenDriver().requireSelectAllInterception(original) { String(window.calls) }
        }
        #expect(window.calls == 1)
        #expect(try original.textSelection.range == NSRange(location: 1, length: 0))
        try original.typePrintableASCII("n")
        #expect(try host.byRole(.textField, name: "Sender").read().value == "qn")
    }

    @Test func aSiblingCanStealSelectAllLeavingTheNextLetterAtTheCaret() throws {
        let monitor = DesktopMonitor()
        defer { monitor.stop() }
        let run = try HiddenDriver().exerciseLabel(.labelHealthy, monitor: monitor, throughWindow: true)
        let route = try #require(run.labelRoute)
        #expect(
            route.suffix(5).elementsEqual([
                Check("sender.position", "0+5"), Check("sender.insert", "q"),
                Check("sender.intercepts", "1"), Check("sender.selection", "1+0"),
                Check("sender.result", "qn"),
            ]))
        try monitor.check()
    }

    @Test func theCleanLayerPredictsTheUnchangedIndicatorBeforeForcingAnotherRedraw() async throws {
        let monitor = DesktopMonitor()
        defer { monitor.stop() }
        let save = try await HiddenDriver().exerciseInvalidation(monitor: monitor)
        #expect(save.pending == [true, false])
        let visible = try #require(simulated(.visible).first { $0.fault == .historyHealthy })
        try save.verify(against: visible)
        for pending in [[], [true], [true, true], [false, true], [false, false], [true, false, true]] {
            #expect(throws: Discrepancy.self) {
                try SaveRepaint(history: save.history, pending: pending).verify(against: visible)
            }
        }
        #expect(throws: Discrepancy.self) { try save.verify(against: save.history) }
        var missing = save.history
        missing.historyRoute?.removeAll { $0.key == "saved.repaint" }
        #expect(throws: Discrepancy.self) {
            try SaveRepaint(history: missing, pending: save.pending).verify(against: visible)
        }
        try monitor.check()
    }

    @Test func aContainingViewCanTakeCommandKBeforeTheButton() throws {
        let monitor = DesktopMonitor()
        defer { monitor.stop() }
        let run = try HiddenDriver().exerciseShortcuts(
            .shortcutsHealthy, monitor: monitor, throughWindow: true)
        #expect(run.linkRoute == "0 link, 1 intercepted")
        try monitor.check()
    }

    @Test func theOtherEditorCanStealCommandLeftFromTheFocusedField() throws {
        let monitor = DesktopMonitor()
        defer { monitor.stop() }
        let run = try HiddenDriver().exerciseRevision(.revisionHealthy, monitor: monitor, throughWindow: true)
        let route = try #require(run.revisionRoute)
        #expect(
            Array(route.suffix(4)) == [
                Check("heading.start", "3+0"), Check("heading.moved", "3+0"),
                Check("heading.intercepts", "1"), Check("heading.edit", "Log!"),
            ])
        try monitor.check()
    }

    @Test func alternateInputsCannotReplaceTheOriginalControlsOrOmitAnObservation() throws {
        let hidden = simulated(.hidden)
        let proof = try Proof(hidden: hidden, visible: simulated(.visible))
        var order = try #require(hidden.first { $0.fault == .orderHealthy })
        order.prefilledField = [Check("before", "seed"), Check("after", "seedx"), Check("mouseDowns", "0")]
        let directButton = try #require(hidden.first { $0.fault == .shortcutsHealthy })
        let directEditor = try #require(hidden.first { $0.fault == .revisionHealthy })
        let directLabel = try #require(hidden.first { $0.fault == .labelHealthy })
        var label = directLabel
        label.labelRoute = [
            Check("delivery", "selected"), Check("sender.overrides", "0"),
            Check("sender.position", "0+5"), Check("sender.insert", "q"),
            Check("sender.intercepts", "1"), Check("sender.selection", "1+0"),
            Check("sender.result", "qn"),
        ]
        var history = try #require(hidden.first { $0.fault == .historyHealthy })
        history.alternateHistories = nil
        let save = SaveRepaint(history: history, pending: [true, false])
        var buttons = directButton
        buttons.linkRoute = "0 link, 1 intercepted"
        var editor = directEditor
        let prefix = try #require(editor.revisionRoute).prefix(3)
        editor.revisionRoute =
            Array(prefix) + [
                Check("heading.start", "3+0"), Check("heading.moved", "3+0"),
                Check("heading.intercepts", "1"), Check("heading.edit", "Log!"),
            ]
        func verify(_ buttons: Run, _ editor: Run) throws {
            try AlternateInputs(order: order, shortcuts: buttons, revision: editor, label: label, save: save)
                .verify(against: proof)
        }
        try verify(buttons, editor)
        let savedLabel = label
        label = directLabel
        #expect(throws: Discrepancy.self) { try verify(buttons, editor) }
        label = savedLabel
        label.labelRoute?[1] = Check("sender.overrides", "1")
        #expect(throws: Discrepancy.self) { try verify(buttons, editor) }
        label = savedLabel
        #expect(throws: Discrepancy.self) { try verify(directButton, editor) }
        #expect(throws: Discrepancy.self) { try verify(buttons, directEditor) }
        for index in try #require(editor.revisionRoute).indices {
            var incomplete = editor
            incomplete.revisionRoute?.remove(at: index)
            #expect(throws: Discrepancy.self) { try verify(buttons, incomplete) }
        }
        buttons.shortcutRoute = expectedShortcutRoute(.shortcutsHealthy, .visible)
        #expect(throws: Discrepancy.self) { try verify(buttons, editor) }
    }
}

private final class DecliningWindow: NSWindow {
    var calls = 0
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.modifierFlags.contains(.command), event.charactersIgnoringModifiers == "a" {
            calls += 1
        }
        return false
    }
}
