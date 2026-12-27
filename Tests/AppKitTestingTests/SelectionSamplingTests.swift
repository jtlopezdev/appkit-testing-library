// SPDX-FileCopyrightText: 2026 AppKitTesting contributors
// SPDX-License-Identifier: MPL-2.0

import AppKit
import AppKitTesting
import Testing

@MainActor
struct SelectionSamplingTests {
    @Test(arguments: [false, true], [false, true])
    func silentReturnInAnOrdinaryTextView(textKit2: Bool, secondary: Bool) throws {
        let view = NSTextView(usingTextLayoutManager: textKit2)
        view.string = "a🦊e\u{301}界x🦊"
        let host = try AppKitHost(view)
        defer { host.close() }
        let item = try host.byRole(.textArea).exactlyOne()
        try item.focus()
        let a = NSRange(location: 1, length: 2)
        let b = NSRange(location: 7, length: 2)
        view.setSelectedRange(a, affinity: .downstream, stillSelecting: false)
        let before = try item.textSelection
        let middle = secondary ? [a, b] : [b]
        let samples = try item.sampleSelection {
            view.setSelectedRanges(
                middle.map { NSValue(range: $0) }, affinity: .downstream, stillSelecting: true)
            try #require(view.selectedRanges.map(\.rangeValue) == middle)
            view.setSelectedRange(a, affinity: .downstream, stillSelecting: true)
        }
        let after = try item.textSelection
        #expect(before == after)
        #expect(samples.observedRangeChange && !samples.observedAffinityChange)
        #expect(samples.intermediateCount > 0)
        #expect((view.textLayoutManager != nil) == textKit2)
        try host.checkIsolation()
    }
}

extension SelectionSamplingTests {
    @Test(arguments: [false, true])
    func silentTextKitOneCaretReturnInAnOwnedWindow(sideOnly: Bool) throws {
        let view = NSTextView(usingTextLayoutManager: false)
        view.string = "a🦊e\u{301}界x🦊"
        let host = try AppKitHost(view)
        defer { host.close() }
        let item = try host.byRole(.textArea).exactlyOne()
        try item.focus()
        let a = NSRange(location: 1, length: 0)
        let b = sideOnly ? a : NSRange(location: 7, length: 0)
        let side: NSSelectionAffinity = sideOnly ? .upstream : .downstream
        view.setSelectedRange(a, affinity: .downstream, stillSelecting: false)
        let before = try item.textSelection
        let samples = try item.sampleSelection {
            view.setSelectedRange(b, affinity: side, stillSelecting: true)
            try #require(view.selectedRange() == b && view.selectionAffinity == side)
            view.setSelectedRange(a, affinity: .downstream, stillSelecting: true)
        }
        #expect(samples.observedRangeChange == !sideOnly)
        #expect(samples.observedAffinityChange == sideOnly)
        #expect(try item.textSelection == before)
        try host.typePrintableASCII("x")
        #expect(view.string.utf16.elementsEqual("ax🦊e\u{301}界x🦊".utf16))
        try host.checkIsolation()
    }

    @Test(arguments: [false, true])
    func redrawsReinstallsAndTypingAttributesAloneDoNotCount(textKit2: Bool) throws {
        let view = NSTextView(usingTextLayoutManager: textKit2)
        view.string = "red red"
        let host = try AppKitHost(view)
        defer { host.close() }
        let item = try host.byRole(.textArea).exactlyOne()
        try item.focus()
        let original = NSRange(location: 0, length: 3)
        view.setSelectedRange(original, affinity: .downstream, stillSelecting: false)
        let samples = try item.sampleSelection {
            view.needsDisplay = true
            view.needsLayout = true
            view.typingAttributes = [.foregroundColor: NSColor.blue]
            view.setSelectedRange(original, affinity: .downstream, stillSelecting: true)
        }
        #expect(samples.intermediateCount > 0)
        #expect(!samples.observedRangeChange && !samples.observedAffinityChange)
        #expect(try item.textSelection.range == original)
        #expect((view.textLayoutManager != nil) == textKit2)
        try host.checkIsolation()
    }

    @Test(arguments: [false, true])
    func affinityAtTheEndpointNeedsNoNotification(textKit2: Bool) throws {
        let view = NSTextView(usingTextLayoutManager: textKit2)
        view.string = "red red"
        let host = try AppKitHost(view)
        defer { host.close() }
        let item = try host.byRole(.textArea).exactlyOne()
        try item.focus()
        let range = NSRange(location: 0, length: 3)
        view.setSelectedRange(range, affinity: .downstream, stillSelecting: false)
        let samples = try item.sampleSelection {
            view.needsLayout = true
            view.setSelectedRange(range, affinity: .upstream, stillSelecting: true)
        }
        #expect(!samples.observedRangeChange && samples.observedAffinityChange)
        #expect(try item.textSelection.nativeAffinity == .upstream)
        try host.checkIsolation()
    }

    @Test(arguments: [false, true])
    func nestedSamplingOfTheActualFieldEditor(search: Bool) throws {
        let field: NSTextField = search ? NSSearchField(string: "red red") : NSTextField(string: "red red")
        let host = try AppKitHost(field)
        defer { host.close() }
        let item = try host.byRole(.textField).exactlyOne()
        try item.focus()
        let editor = try #require(field.currentEditor() as? NSTextView)
        let a = NSRange(location: 0, length: 3)
        let b = NSRange(location: 4, length: 3)
        editor.setSelectedRange(a, affinity: .downstream, stillSelecting: false)
        let original = try item.textSelection
        let outer = try item.sampleSelection {
            let inner = try item.sampleSelection {
                editor.needsLayout = true
                editor.setSelectedRange(b, affinity: .downstream, stillSelecting: true)
                try #require(editor.selectedRange() == b)
                editor.setSelectedRange(a, affinity: .downstream, stillSelecting: true)
            }
            #expect(inner.observedRangeChange && !inner.observedAffinityChange)
        }
        #expect(outer.observedRangeChange && !outer.observedAffinityChange)
        #expect(try item.textSelection == original)
        #expect(field.currentEditor() === editor)
        try host.typePrintableASCII("x")
        #expect(editor.string == "x red")
        try host.checkIsolation()
    }

    @Test func accessRevokedOnlyForOneRedraw() throws {
        let editor = SamplingEditor()
        editor.string = "private text"
        let host = try AppKitHost(editor)
        defer { host.close() }
        let item = try host.byRole(.textArea).exactlyOne()
        try item.focus()
        let window = try #require(editor.window)
        var calls = 0
        let message = expectFailure(.unsupported) {
            _ = try item.sampleSelection {
                calls += 1
                editor.denied = true
                window.viewsNeedDisplay = true
                editor.denied = false
            }
        }
        #expect(calls == 1 && editor.deniedReads == 0)
        #expect(!message.contains("private text"))
        editor.denied = true
        expectFailure(.unsupported) {
            _ = try item.sampleSelection { calls += 1 }
        }
        #expect(calls == 1 && editor.deniedReads == 0)
        editor.denied = false
        #expect(try item.textSelection.range.length == 0)
        try host.checkIsolation()
    }

    @Test(arguments: [false, true])
    func anAccessibleTextAreaWithoutANativeEditorCannotBeSampled(enabled: Bool) throws {
        let surface = SamplingSurface()
        surface.setAccessibilityElement(true)
        surface.setAccessibilityRole(.textArea)
        surface.setAccessibilityEnabled(enabled)
        surface.setAccessibilityLabel("Console")
        let host = try AppKitHost(surface)
        defer { host.close() }
        let item = try host.byRole(.textArea, name: "Console").exactlyOne()
        try item.focus()
        var calls = 0
        expectFailure(enabled ? .unsupported : .disabled) { _ = try item.sampleSelection { calls += 1 } }
        #expect(calls == 0)
        try host.checkIsolation()
    }

    @Test(arguments: [false, true])
    func oneDifferentResponderAnswerCannotSubstituteAnotherEditor(redraw: Bool) throws {
        let window = SamplingWindow(
            contentRect: NSRect(x: 0, y: 0, width: 300, height: 100),
            styleMask: .titled, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let editor = NSTextView()
        window.contentView = editor
        let host = try AppKitHost(window: window)
        defer { host.close() }
        let item = try host.byRole(.textArea).exactlyOne()
        try item.focus()
        let other = SamplingEditor()
        other.denied = true
        func run(_ position: Int?) throws -> Int {
            var reads = 0
            window.substitute = {
                reads += 1
                return position == reads ? other : nil
            }
            defer { window.substitute = nil }
            var calls = 0
            other.deniedReads = 0
            do {
                let samples = try item.sampleSelection {
                    calls += 1
                    if redraw { window.viewsNeedDisplay = true }
                }
                #expect(calls == 1 && !samples.observedRangeChange && !samples.observedAffinityChange)
            } catch let error as AppKitTestError where position != nil && error.reason == .noFocus {
                #expect(calls <= 1)
            }
            #expect(other.deniedReads == 0, "Responder answer \(String(describing: position))")
            return reads
        }
        let count = try run(nil)
        try #require(count > 0)
        for index in 1...count {
            let reached = try run(index)
            try #require(reached >= index)
        }
        #expect(window.firstResponder === editor)
        try host.checkIsolation()
    }

    @Test(arguments: [false, true])
    func aWindowCheckCanWithdrawPermissionBeforeANativeRead(sampling: Bool) throws {
        let editor = SamplingEditor()
        let window = SamplingWindow(
            contentRect: NSRect(x: 0, y: 0, width: 300, height: 100),
            styleMask: .titled, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        window.contentView = editor
        let host = try AppKitHost(window: window)
        defer { host.close() }
        let item = try host.byRole(.textArea).exactlyOne()
        try item.focus()
        func arm() {
            editor.afterPermission = { window.onCheck = { editor.denied = true } }
        }
        defer {
            editor.afterPermission = nil
            window.onCheck = nil
        }
        expectFailure(.unsupported) {
            if sampling {
                _ = try item.sampleSelection {
                    arm()
                    window.viewsNeedDisplay = true
                }
            } else {
                arm()
                _ = try item.textSelection
            }
        }
        #expect(editor.denied && editor.deniedReads == 0)
        editor.afterPermission = nil
        window.onCheck = nil
        editor.denied = false
        try host.checkIsolation()
    }

    @Test func installingObserversCanRevokeAccessBeforeTheOperation() throws {
        let editor = SamplingEditor(usingTextLayoutManager: true)
        let host = try AppKitHost(editor)
        defer { host.close() }
        let item = try host.byRole(.textArea).exactlyOne()
        try item.focus()
        editor.denyOnManagerRead = true
        var calls = 0
        expectFailure(.unsupported) {
            _ = try item.sampleSelection { calls += 1 }
        }
        #expect(editor.denied && editor.deniedReads == 0 && calls == 0)
        editor.denied = false
        try host.checkIsolation()
    }

    @Test func recursionIsBoundedAndThrowingUnregistersObservers() throws {
        enum Stop: Error { case now }
        let editor = SamplingEditor()
        let host = try AppKitHost(editor)
        defer { host.close() }
        let item = try host.byRole(.textArea).exactlyOne()
        try item.focus()
        let window = try #require(editor.window)
        var calls = 0
        #expect(throws: Stop.now) {
            _ = try item.sampleSelection {
                calls += 1
                editor.redrawInGetter = true
                window.viewsNeedDisplay = true
                editor.redrawInGetter = false
                throw Stop.now
            }
        }
        #expect(calls == 1 && editor.reentries == 1)
        let reads = editor.reads
        window.viewsNeedDisplay = true
        #expect(editor.reads == reads)
        let quiet = try item.sampleSelection {}
        #expect(!quiet.observedRangeChange && !quiet.observedAffinityChange && quiet.intermediateCount == 0)
        try host.checkIsolation()
    }

    @Test func switchingClientsCannotAuthorizeSamplingAnotherField() throws {
        let first = NSTextField(string: "old")
        let other = NSTextField(string: "new")
        first.setAccessibilityLabel("First")
        other.setAccessibilityLabel("Other")
        let panel = NSStackView(views: [first, other])
        let host = try AppKitHost(panel)
        defer { host.close() }
        let item = try host.byRole(.textField, name: "First").exactlyOne()
        let second = try host.byRole(.textField, name: "Other").exactlyOne()
        try item.focus()
        let editor = try #require(first.currentEditor())
        expectFailure(.noFocus) {
            _ = try item.sampleSelection {
                try second.focus()
                try #require(other.currentEditor() === editor)
                try item.focus()
            }
        }
        #expect(first.currentEditor() === editor)
        try host.checkIsolation()
    }

    @Test func secureAndUnfocusedFieldsDoNotStartAnOperation() throws {
        let field = NSSecureTextField(string: "private")
        let host = try AppKitHost(field)
        defer { host.close() }
        let item = try host.byRole(.textField).exactlyOne()
        var calls = 0
        expectFailure(.noFocus) { _ = try item.sampleSelection { calls += 1 } }
        try item.focus()
        let message = expectFailure(.unsupported) { _ = try item.sampleSelection { calls += 1 } }
        #expect(!message.contains("private") && calls == 0)
        try host.checkIsolation()
    }
}

private final class SamplingSurface: NSView {
    override var acceptsFirstResponder: Bool { true }
}

private final class SamplingWindow: NSWindow {
    var substitute: (() -> NSResponder?)?
    override var firstResponder: NSResponder? { substitute?() ?? super.firstResponder }

    var onCheck: (() -> Void)?
    override var isMainWindow: Bool {
        onCheck?()
        return super.isMainWindow
    }
}

private final class SamplingEditor: NSTextView {
    var afterPermission: (() -> Void)?
    var denyOnManagerRead = false

    override var textLayoutManager: NSTextLayoutManager? {
        if denyOnManagerRead {
            denyOnManagerRead = false
            denied = true
        }
        return super.textLayoutManager
    }

    var denied = false
    var deniedReads = 0
    var reads = 0
    var redrawInGetter = false
    var reentries = 0

    override func isAccessibilitySelectorAllowed(_ selector: Selector) -> Bool {
        if selector == #selector(NSAccessibilityProtocol.accessibilitySelectedText) { afterPermission?() }
        if denied && selector == #selector(NSAccessibilityProtocol.accessibilitySelectedTextRange) {
            return false
        }
        return super.isAccessibilitySelectorAllowed(selector)
    }

    override var selectedRanges: [NSValue] {
        get {
            reads += 1
            if denied { deniedReads += 1 }
            if redrawInGetter && reentries < 5 {
                reentries += 1
                window?.viewsNeedDisplay = true
            }
            return super.selectedRanges
        }
        set { super.selectedRanges = newValue }
    }
}
