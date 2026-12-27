import AppKit
import AppKitTesting
import Testing

@MainActor
struct SelectionConfirmationTests {
    enum Change: CaseIterable {
        case selection, selectionAndReturn, focus, name, access, close
    }

    enum Action: CaseIterable { case selectAll, center, stableCenter }

    @Test(arguments: Action.allCases, Change.allCases)
    func checkingTheControlCanChangeTheSelectionAfterDelivery(action: Action, change: Change) throws {
        for textKit2 in [false, true] {
            try check(action, change: change, textKit2: textKit2)
        }
    }

    private func check(_ action: Action, change: Change, textKit2: Bool) throws {
        let editor = ConfirmingEditor(usingTextLayoutManager: textKit2)
        editor.isRichText = false
        editor.isVerticallyResizable = false
        editor.font = NSFont.systemFont(ofSize: 13)
        editor.alignment = .center
        editor.string = "MMMM"
        editor.setAccessibilityLabel("Title")
        let next = NSTextField(string: "Other")
        let panel = NSView()
        editor.frame = NSRect(x: 20, y: 80, width: 280, height: 20)
        next.frame = NSRect(x: 20, y: 20, width: 300, height: 25)
        panel.addSubview(editor)
        panel.addSubview(next)
        let host = try AppKitHost(panel)
        defer { host.close() }
        let item = try host.byRole(.textArea, name: "Title").exactlyOne()
        try item.focus()
        let expected =
            action == .selectAll ? NSRange(location: 0, length: 4) : NSRange(location: 2, length: 0)
        let last = NSRange(location: 3, length: 1)
        editor.setSelectedRange(NSRange(location: 0, length: 0))
        editor.action = action
        editor.onConfirmation = {
            switch change {
            case .selection: editor.setSelectedRange(last)
            case .selectionAndReturn:
                editor.setSelectedRange(last)
                #expect(editor.selectedRange() == last)
                editor.setSelectedRange(expected)
            case .focus: _ = panel.window?.makeFirstResponder(next)
            case .name: editor.setAccessibilityLabel("Replaced")
            case .access: editor.denied = true
            case .close: host.close()
            }
        }
        defer { editor.onConfirmation = nil }
        let reason: AppKitTestError.Reason =
            switch change {
            case .selection, .selectionAndReturn, .focus: .rejected
            case .name: .stale
            case .access: .unsupported
            case .close: .closed
            }
        let message = expectFailure(reason) {
            switch action {
            case .selectAll: try item.selectAllText()
            case .center: try item.placeCaretAtCenter()
            case .stableCenter: try item.placeCaretAtCenter(requiringStableIndex: true)
            }
        }
        #expect(!message.contains("MMMM"))
        #expect(editor.deliveries == 1)
        #expect(editor.onConfirmation == nil)
        if change == .close {
            expectFailure(.closed) { try host.checkIsolation() }
            return
        }
        #expect(editor.string == "MMMM" && next.stringValue == "Other")
        #expect(editor.selectedRange() == (change == .selection ? last : expected))
        #expect((panel.window?.firstResponder === editor) == (change != .focus))
        if change == .selection {
            try host.typePrintableASCII("x")
            #expect(editor.string == "MMMx")
        }
        try host.checkIsolation()
    }
}

private final class ConfirmingEditor: NSTextView {
    var action: SelectionConfirmationTests.Action?
    var onConfirmation: (() -> Void)?
    private(set) var deliveries = 0
    private var validating = false
    var denied = false

    override func selectAll(_ sender: Any?) {
        super.selectAll(sender)
        deliveries += 1
    }

    override func setSelectedRange(
        _ range: NSRange, affinity: NSSelectionAffinity, stillSelecting: Bool
    ) {
        super.setSelectedRange(range, affinity: affinity, stillSelecting: stillSelecting)
        if action == .center || action == .stableCenter { deliveries += 1 }
    }

    override func hasMarkedText() -> Bool {
        if deliveries == 1 { validating = true }
        return super.hasMarkedText()
    }

    override func accessibilityLabel() -> String? {
        if validating {
            let callback = onConfirmation
            onConfirmation = nil
            action = nil
            callback?()
        }
        return super.accessibilityLabel()
    }

    override func isAccessibilitySelectorAllowed(_ selector: Selector) -> Bool {
        if denied && selector == #selector(NSAccessibilityProtocol.accessibilitySelectedText) {
            return false
        }
        return super.isAccessibilitySelectorAllowed(selector)
    }
}
