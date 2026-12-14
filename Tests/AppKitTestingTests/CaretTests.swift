import AppKit
import AppKitTesting
import Testing

@MainActor
struct CaretTests {
    enum Example: CaseIterable {
        case left, center, right, emoji, combining

        var setup: (NSTextAlignment, String, Int, String) {
            switch self {
            case .left: (.left, "seed", 4, "seedx")
            case .center: (.center, "abcd", 2, "abxcd")
            case .right: (.right, "seed", 0, "xseed")
            case .emoji: (.center, "A🌙🌙A", 3, "A🌙x🌙A")
            case .combining: (.center, "e\u{301}e\u{301}", 2, "e\u{301}xe\u{301}")
            }
        }
    }

    @Test(arguments: Example.allCases, [false, true])
    func aCenterInsertionPreservesTheSurroundingText(_ example: Example, stable: Bool) throws {
        let (alignment, initial, offset, expected) = example.setup
        let field = NSTextField(string: initial)
        field.setAccessibilityLabel("Note")
        field.frame = NSRect(x: 124, y: 346, width: 332, height: 28)
        field.alignment = alignment
        field.font = NSFont.monospacedSystemFont(ofSize: 16, weight: .regular)
        let root = NSView()
        root.addSubview(field)
        let host = try AppKitHost(root)
        defer { host.close() }
        let note = host.byRole(.textField, name: "Note")
        let original = try note.get()
        if stable {
            try original.placeCaretAtCenterIfStable()
        } else {
            // Preserve source compatibility with an inferred method reference.
            let place = original.placeCaretAtCenter
            try place()
        }
        let editor = try #require(field.currentEditor() as? NSTextView)
        let point = field.convert(NSPoint(x: field.bounds.midX, y: field.bounds.midY), to: editor)
        let hit = editor.characterIndexForInsertion(at: point)
        #expect(hit == offset)
        #expect(try original.textSelection().range == NSRange(location: offset, length: 0))
        #expect(editor.selectedRange() == NSRange(location: offset, length: 0))
        #expect(try original.hasFocus())
        try host.typeText("x")
        #expect(editor.string.utf8.elementsEqual(expected.utf8))
        #expect(try note.get().value?.utf8.elementsEqual(expected.utf8) == true)
        #expect(try original.textSelection().range == NSRange(location: offset + 1, length: 0))
        #expect(field.currentEditor() === editor && root.window?.firstResponder === editor)
        #expect(original.value == initial)
        try host.checkIsolation()
    }
}
extension CaretTests {
    @Test(arguments: [false, true], [false, true])
    func theMiddleLineOfAPlainTextViewUsesItsOwnLayoutEngine(_ modern: Bool, stable: Bool) throws {
        let editor = NSTextView(usingTextLayoutManager: modern)
        editor.isRichText = false
        editor.isVerticallyResizable = false
        editor.textContainer?.widthTracksTextView = true
        editor.font = .monospacedSystemFont(ofSize: 16, weight: .regular)
        editor.string = "one\nab🌙🌙cd\nend"
        editor.alignment = .center
        let host = try AppKitHost(editor, size: NSSize(width: 260, height: 57))
        defer { host.close() }
        let text = try host.getByRole(.textArea)
        if stable {
            try text.placeCaretAtCenterIfStable()
        } else {
            try text.placeCaretAtCenter()
        }
        #expect(editor.selectedRange() == NSRange(location: 8, length: 0))
        #expect(try text.textSelection().range == editor.selectedRange())
        #expect(try text.hasFocus())
        try host.typeText("X")
        #expect(editor.string == "one\nab🌙X🌙cd\nend")
        #expect(try host.getByRole(.textArea).value == editor.string)
        #expect((editor.textLayoutManager != nil) == modern)
        try host.checkIsolation()
    }

    @Test(arguments: [false, true])
    func losingTheEditorStopsBeforeReadingOrSelectingInTheNextClient(_ neighboringPoint: Bool) throws {
        let root = NSView()
        let first = NSTextField(string: "first")
        let next = NSTextField(string: "next")
        for (field, y) in [(first, 60), (next, 20)] {
            field.setAccessibilityLabel(field.stringValue)
            field.frame = NSRect(x: 20, y: y, width: 200, height: 28)
            root.addSubview(field)
        }
        let owner = CaretEditorOwner()
        let host = try AppKitHost(root)
        let window = try #require(root.window)
        window.delegate = owner
        defer {
            window.delegate = nil
            host.close()
        }
        let source = try host.getByRole(.textField, name: "first")
        try source.focus()
        let editor = owner.editor
        try #require(first.currentEditor() === editor)
        let transfer = {
            _ = window.makeFirstResponder(next)
            // Let AppKit finish the new field's own initial layout before
            // counting any further inspection of its composition.
            root.layoutSubtreeIfNeeded()
            editor.checkForLateReads = true
        }
        if neighboringPoint {
            editor.afterIndex = { editor.afterIndex = transfer }
        } else {
            editor.afterIndex = transfer
        }
        expectFailure(.noFocus) {
            if neighboringPoint {
                try source.placeCaretAtCenterIfStable()
            } else {
                try source.placeCaretAtCenter()
            }
        }
        editor.checkForLateReads = false
        #expect(editor.lateReads == 0)
        #expect(editor.afterIndex == nil)
        #expect(first.stringValue == "first")
        #expect(next.currentEditor() === editor && window.firstResponder === editor)
        #expect(editor.string == "next" && editor.selectedRange() == NSRange(location: 0, length: 4))
        #expect(try host.getByRole(.textField, name: "next").hasFocus())
        try host.checkIsolation()
    }

    @Test func placementChecksThePreviousFieldsCommitActionBeforeChangingFocus() throws {
        let root = NSView()
        let first = NSTextField(string: "Draft")
        let next = NSTextField(string: "Next")
        for (field, y) in [(first, 60), (next, 20)] {
            field.setAccessibilityLabel(field.stringValue)
            field.frame = NSRect(x: 20, y: y, width: 200, height: 28)
            root.addSubview(field)
        }
        let host = try AppKitHost(root)
        let other = SearchReceiver()
        let second = try AppKitHost(other)
        defer {
            host.close()
            second.close()
        }
        let draft = try host.getByRole(.textField, name: "Draft")
        try draft.focus()
        try host.typeText("new")
        let editor = try #require(first.currentEditor())
        first.target = other
        first.action = #selector(SearchReceiver.cancel)
        first.cell?.sendsActionOnEndEditing = true
        expectFailure(.isolation) { try host.getByRole(.textField, name: "Next").placeCaretAtCenter() }
        #expect(other.cancels == 0)
        #expect(try draft.hasFocus())
        #expect(first.currentEditor() === editor && editor.string == "new")
        #expect(next.stringValue == "Next")
        try host.checkIsolation()
        try second.checkIsolation()
    }

    @Test func secureOrRestrictedFieldsNeverReceiveFocusForACaretRequest() throws {
        for field: NSTextField in [NSSecureTextField(), NoSelectionField()] {
            field.stringValue = "hidden data"
            let host = try AppKitHost(field)
            defer { host.close() }
            let element = try host.getByRole(.textField)
            let message = expectFailure(.unsupported) { try element.placeCaretAtCenter() }
            #expect(!message.contains("hidden data"))
            #expect(field.currentEditor() == nil)
            #expect(try !element.hasFocus())
            try host.checkIsolation()
        }
    }

    @Test func richFieldContentRequiresAVisibleClickBeforeChangingFocus() throws {
        let field = NSTextField(string: "formatted")
        field.allowsEditingTextAttributes = true
        let host = try AppKitHost(field)
        defer { host.close() }
        let item = try host.getByRole(.textField)
        expectFailure(.unsupported) { try item.placeCaretAtCenter() }
        #expect(field.currentEditor() == nil)
        #expect(try !item.hasFocus())
        #expect(field.stringValue == "formatted")
        try host.checkIsolation()
    }

    enum Change: CaseIterable {
        case hide, cover, move, disable, changeText, changeLayout, denyAccess, reparent
        case refuseProposal, refuseSelection, marked, richText, denySubrole
        var reason: AppKitTestError.Reason {
            switch self {
            case .hide, .changeText, .reparent: .stale
            case .cover, .move, .changeLayout: .notHittable
            case .disable: .disabled
            case .denyAccess, .marked, .richText, .denySubrole: .unsupported
            case .refuseProposal, .refuseSelection: .rejected
            }
        }
    }

    @Test(arguments: Change.allCases)
    func thePositionMustStillBeValidWhenTheEditorReceivesIt(_ change: Change) throws {
        let root = NSView()
        let original = NSView(frame: NSRect(x: 12, y: 40, width: 220, height: 40))
        original.setAccessibilityElement(true)
        original.setAccessibilityRole(.group)
        let editor = CaretEditor(frame: NSRect(x: 10, y: 5, width: 200, height: 24))
        root.addSubview(original)
        original.addSubview(editor)
        editor.isRichText = false
        editor.isVerticallyResizable = false
        editor.string = "abc"
        let host = try AppKitHost(root)
        defer { host.close() }
        let group = try host.getByRole(.group)
        let handle = try host.getByRole(.textArea, within: group)
        try handle.focus()
        editor.setSelectedRange(NSRange(location: 0, length: 0))
        if change == .marked {
            editor.setMarkedText(
                "x", selectedRange: NSRange(location: 1, length: 0),
                replacementRange: NSRange(location: NSNotFound, length: 0))
            try #require(editor.hasMarkedText())
        } else {
            editor.afterIndex = {
                switch change {
                case .hide: editor.isHidden = true
                case .cover: original.addSubview(NSView(frame: editor.frame))
                case .move: editor.frame.origin.x += 4
                case .disable: editor.isEditable = false
                case .changeText:
                    editor.string = "def"
                    // Replacing the string can itself collapse at its end.
                    // Set the application's new selection apart from that index.
                    editor.setSelectedRange(NSRange(location: 1, length: 0))
                case .changeLayout: editor.alignment = .right
                case .denyAccess: editor.denied = true
                case .denySubrole: editor.denySubrole = true
                case .richText: editor.isRichText = true
                case .reparent: root.addSubview(editor)
                case .refuseProposal: editor.rejectProposal = true
                case .refuseSelection: editor.rejectSelection = true
                case .marked: break
                }
            }
        }
        expectFailure(change.reason) { try handle.placeCaretAtCenter() }
        #expect(editor.afterIndex == nil)
        #expect(editor.refusals == (change == .refuseSelection ? 1 : 0))
        if change == .marked {
            #expect(editor.hasMarkedText())
            #expect(editor.string == "xabc")
        } else {
            #expect(editor.string == (change == .changeText ? "def" : "abc"))
            #expect(editor.selectedRange() != NSRange(location: 3, length: 0))
            if change == .changeText { #expect(editor.selectedRange() == NSRange(location: 1, length: 0)) }
        }
        try host.checkIsolation()
    }

    @Test(arguments: [NSNotFound, -1, 1, 3, 12])
    func theIndexCannotSplitAnEmojiOrCombiningSequence(_ index: Int) throws {
        let editor = CaretEditor()
        editor.string = "🌙e\u{301}"
        editor.isRichText = false
        let host = try AppKitHost(editor)
        defer { host.close() }
        let handle = try host.getByRole(.textArea)
        try handle.focus()
        let original = editor.selectedRange()
        editor.reportedIndex = index
        expectFailure(.rejected) { try handle.placeCaretAtCenter() }
        #expect(editor.selectedRange() == original)
        #expect(editor.string == "🌙e\u{301}")
        #expect(try handle.hasFocus())
        try host.checkIsolation()
    }
}

private final class NoSelectionField: NSTextField {
    override func isAccessibilitySelectorAllowed(_ selector: Selector) -> Bool {
        selector != #selector(NSAccessibilityProtocol.accessibilitySelectedText)
            && super.isAccessibilitySelectorAllowed(selector)
    }
}

@MainActor
private final class CaretEditorOwner: NSObject, NSWindowDelegate {
    let editor = CaretEditor()
    func windowWillReturnFieldEditor(_ sender: NSWindow, to client: Any?) -> Any? {
        editor.isFieldEditor = true
        return editor
    }
}

private final class CaretEditor: NSTextView {
    var afterIndex: (() -> Void)?
    var reportedIndex: Int?
    var checkForLateReads = false
    var lateReads = 0

    override func hasMarkedText() -> Bool {
        if checkForLateReads { lateReads += 1 }
        return super.hasMarkedText()
    }
    var denied = false
    var denySubrole = false
    var rejectProposal = false
    var rejectSelection = false
    var refusals = 0

    override func isAccessibilitySelectorAllowed(_ selector: Selector) -> Bool {
        if denySubrole && selector == #selector(NSAccessibilityProtocol.accessibilitySubrole) { return false }
        if denied && selector == #selector(NSAccessibilityProtocol.accessibilitySelectedText) { return false }
        return super.isAccessibilitySelectorAllowed(selector)
    }

    override func characterIndexForInsertion(at point: NSPoint) -> Int {
        let index = reportedIndex ?? super.characterIndexForInsertion(at: point)
        let change = afterIndex
        afterIndex = nil
        change?()
        return index
    }

    override func selectionRange(forProposedRange range: NSRange, granularity: NSSelectionGranularity)
        -> NSRange
    {
        if rejectProposal { return selectedRange() }
        return super.selectionRange(forProposedRange: range, granularity: granularity)
    }

    override func setSelectedRange(
        _ range: NSRange, affinity: NSSelectionAffinity, stillSelecting: Bool
    ) {
        if rejectSelection {
            refusals += 1
            return
        }
        super.setSelectedRange(range, affinity: affinity, stillSelecting: stillSelecting)
    }
}
