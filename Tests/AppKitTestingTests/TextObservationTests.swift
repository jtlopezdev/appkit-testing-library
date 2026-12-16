import AppKit
import AppKitTesting
import Testing

@MainActor
struct TextObservationTests {
    enum Unavailable: CaseIterable { case selectAllStart, selectAllRecheck, centerRecheck }

    @Test(arguments: [false, true], Unavailable.allCases)
    func theSnapshotCannotReplaceAMissingLiveValue(textKit2: Bool, during: Unavailable) throws {
        let view = ChangingDocument(usingTextLayoutManager: textKit2)
        view.isRichText = false
        view.isVerticallyResizable = false
        view.font = .monospacedSystemFont(ofSize: 16, weight: .regular)
        view.string = "MMMM"
        view.alignment = .center
        let host = try AppKitHost(view, size: NSSize(width: 240, height: 28))
        defer { host.close() }
        let item = try host.byRole(.textArea).exactlyOne()
        try item.focusForEditing()
        let start = NSRange(location: 1, length: 0)
        view.setSelectedRange(start)
        try #require(item.atLookup.value == "MMMM")
        try #require(try item.textSelection().range == start)

        // The getter fails just once. A retry or a fallback to item.value
        // would hide the lost observation and replace the wrong characters.
        view.readsBeforeOmission = during == .selectAllRecheck ? 1 : 0
        let report = expectFailure(.unsupported) {
            if during == .centerRecheck {
                try item.placeCaretAtCenter()
            } else {
                try item.selectAllText()
            }
        }
        #expect(!report.contains("MMMM"))
        #expect(view.omittedValue)
        #expect(view.selectionCalls == 0)
        #expect(view.selectedRange() == start && view.string == "MMMM")
        #expect(try item.hasFocusNow())
        #expect(try item.textSelection().range == start)
        try host.insertText("!")
        #expect(try host.byRole(.textArea).read().value == "M!MMM")
        try host.checkIsolation()
    }

    @Test(arguments: [false, true])
    func movementOnFocusStopsCaretLookupAtTheOldPoint(textKit2: Bool) throws {
        let root = NSView()
        let view = ChangingDocument(usingTextLayoutManager: textKit2)
        view.isRichText = false
        view.isVerticallyResizable = false
        view.frame = NSRect(x: 20, y: 40, width: 240, height: 28)
        view.string = "MMMM"
        root.addSubview(view)
        let host = try AppKitHost(root)
        defer { host.close() }
        let item = try host.byRole(.textArea).exactlyOne()
        try #require(try !item.hasFocusNow())
        try #require(try item.geometry().isCenterHittable)

        // Both points are still inside the editor, but the original point
        // can now refer to a different character.
        view.moveOnFocus = true
        expectFailure(.notHittable) { try item.placeCaretAtCenter() }
        #expect(view.moved && view.frame.minX == 60)
        #expect(try item.hasFocusNow())
        #expect(view.indexLookups == 0 && view.selectionCalls == 0)
        #expect(view.selectedRange() == NSRange(location: 1, length: 0))
        #expect(try item.geometry().isCenterHittable)
        try host.insertText("!")
        #expect(try host.byRole(.textArea).read().value == "M!MMM")
        try host.checkIsolation()
    }
}

private final class ChangingDocument: NSTextView {
    var readsBeforeOmission: Int?
    var moveOnFocus = false
    private(set) var omittedValue = false
    private(set) var moved = false
    private(set) var indexLookups = 0
    private(set) var selectionCalls = 0

    override func accessibilityValue() -> String? {
        if let count = readsBeforeOmission {
            if count == 0 {
                omittedValue = true
                readsBeforeOmission = nil
                return nil
            }
            readsBeforeOmission = count - 1
        }
        return super.accessibilityValue()
    }

    override func becomeFirstResponder() -> Bool {
        let result = super.becomeFirstResponder()
        if result && moveOnFocus {
            moveOnFocus = false
            frame.origin.x += 40
            setSelectedRange(NSRange(location: 1, length: 0))
            moved = true
        }
        return result
    }

    override func characterIndexForInsertion(at point: NSPoint) -> Int {
        if moved { indexLookups += 1 }
        return super.characterIndexForInsertion(at: point)
    }

    override func selectAll(_ sender: Any?) {
        if omittedValue { selectionCalls += 1 }
        super.selectAll(sender)
    }

    override func setSelectedRange(
        _ range: NSRange, affinity: NSSelectionAffinity, stillSelecting: Bool
    ) {
        if omittedValue || moved { selectionCalls += 1 }
        super.setSelectedRange(range, affinity: affinity, stillSelecting: stillSelecting)
    }
}
