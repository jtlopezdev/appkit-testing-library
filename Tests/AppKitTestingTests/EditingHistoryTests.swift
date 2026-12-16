import AppKit
import AppKitTesting
import Testing

/// Compare the library with window delivery and responder commands. The
/// independent inputs stay inside their own hidden windows. No event is posted.
@MainActor
struct EditingHistoryTests {
    enum Boundary: CaseIterable {
        case uninterrupted, afterTyping, afterSelection, afterReplacement, beforeUndo, everyKey,
            breakCoalescing

        var twoSteps: Bool { self == .afterTyping || self == .afterSelection || self == .everyKey }

        func wait(after key: Int) -> Bool {
            switch self {
            case .afterTyping: key == 2
            case .afterSelection: key == 4
            case .afterReplacement: key == 5
            case .beforeUndo: key == 7
            case .everyKey: true
            default: false
            }
        }
    }

    @Test(arguments: Boundary.allCases, [true, false])
    func undoAndRedoInBothTextSystems(_ boundary: Boundary, textKit2: Bool) async throws {
        let input = try Editor(textKit2)
        let events = try Editor(textKit2)
        let native = try Editor(textKit2)
        let editors = [input, events, native]
        defer { for editor in editors { editor.close() } }
        for editor in editors {
            try #require(editor.view.undoManager === editor.manager && editor.manager.groupsByEvent)
            try #require(!editor.manager.canUndo && !editor.manager.canRedo)
        }

        func check(_ phase: String, _ expected: String, _ range: NSRange? = nil) throws {
            let reference = native.view.selectedRange()
            let substring = (native.view.string as NSString).substring(with: reference)
            if let range { #expect(reference == range, "\(phase)") }
            for editor in editors {
                let current = try editor.host.byRole(.textArea).exactlyOne()
                let selection = try current.textSelection()
                #expect(editor.view.string == expected && current.atLookup.value == expected, "\(phase)")
                #expect(editor.view.selectedRange() == reference && selection.range == reference, "\(phase)")
                #expect(selection.text == substring, "\(phase)")
                #expect(editor.changes == native.changes, "\(phase)")
                #expect(editor.history == native.history, "\(phase)")
                #expect(editor.manager.groupingLevel == native.manager.groupingLevel, "\(phase)")
                #expect(editor.manager.canUndo == native.manager.canUndo, "\(phase)")
                #expect(editor.manager.canRedo == native.manager.canRedo, "\(phase)")
                try #require(current.atLookup.isFocused && editor.view.window?.firstResponder === editor.view)
                try #require((editor.view.textLayoutManager != nil) == textKit2)
                try editor.host.checkIsolation()
            }
        }

        let keys: [(String, UInt16, NSEvent.ModifierFlags)] = [
            ("a", 0, []), ("b", 11, []), ("c", 8, []),
            ("\u{f702}", 123, [.function, .numericPad]),
            ("\u{f703}", 124, [.function, .numericPad, .shift]),
            ("D", 2, .shift), ("\u{7f}", 51, []), ("y", 16, []),
        ]
        let expected = ["a", "ab", "abc", "abc", "abc", "abD", "ab", "aby"]
        for (i, key) in keys.enumerated() {
            switch i {
            case 3:
                try input.host.pressKey(.leftArrow)
                native.view.moveLeft(nil)
            case 4:
                try input.host.pressKey(.rightArrow, modifiers: .shift)
                native.view.moveRightAndModifySelection(nil)
            case 6:
                try input.host.pressKey(.delete)
                native.view.deleteBackward(nil)
            default:
                try input.host.typePrintableASCII(key.0)
                native.view.insertText(key.0, replacementRange: NSRange(location: NSNotFound, length: 0))
            }
            try events.sendToWindow(key.0, code: key.1, flags: key.2)
            if boundary == .breakCoalescing && i == 2 {
                for editor in editors { editor.view.breakUndoCoalescing() }
            }
            if boundary.wait(after: i) {
                try await input.host.waitUntil("all editors finish grouping", timeout: .seconds(30)) {
                    editors.allSatisfy { $0.manager.groupingLevel == 0 }
                }
            }
            let location = (i == 3 || i == 4) ? 2 : expected[i].utf16.count
            try check("key \(i)", expected[i], NSRange(location: location, length: i == 4 ? 1 : 0))
        }
        try #require(native.changes == 6 && native.history.isEmpty)

        let undos = boundary.twoSteps ? ["abc", ""] : [""]
        let redos = boundary.twoSteps ? ["abc", "aby"] : ["aby"]
        var history: [String] = []
        for (direction, states) in [("undo", undos), ("redo", redos)] {
            for state in states {
                for editor in editors {
                    if direction == "undo" {
                        try #require(editor.manager.canUndo)
                        editor.manager.undo()
                    } else {
                        try #require(editor.manager.canRedo)
                        editor.manager.redo()
                    }
                }
                history.append(direction)
                #expect(native.history == history)
                try check(direction, state)
            }
            #expect(direction == "undo" ? !native.manager.canUndo : !native.manager.canRedo)
        }
    }
}

@MainActor
private final class Editor: NSObject, NSTextViewDelegate {
    let view: NSTextView
    let host: AppKitHost
    let manager = UndoManager()
    var changes = 0
    var history: [String] = []

    init(_ textKit2: Bool) throws {
        let view = NSTextView(usingTextLayoutManager: textKit2)
        view.isRichText = false
        view.isAutomaticSpellingCorrectionEnabled = false
        view.isContinuousSpellCheckingEnabled = false
        view.isAutomaticTextReplacementEnabled = false
        view.allowsUndo = true
        self.view = view
        host = try AppKitHost(view)
        super.init()
        view.delegate = self
        try host.byRole(.textArea).exactlyOne().focusForEditing()
        for name in [Notification.Name.NSUndoManagerDidUndoChange, .NSUndoManagerDidRedoChange] {
            NotificationCenter.default.addObserver(
                self, selector: #selector(changed), name: name, object: manager)
        }
    }

    func close() {
        NotificationCenter.default.removeObserver(self)
        view.delegate = nil
        host.close()
    }

    func undoManager(for view: NSTextView) -> UndoManager? { manager }
    func textDidChange(_ notification: Notification) { changes += 1 }

    @objc private func changed(_ notification: Notification) {
        history.append(notification.name == .NSUndoManagerDidUndoChange ? "undo" : "redo")
    }

    func sendToWindow(_ text: String, code: UInt16, flags: NSEvent.ModifierFlags) throws {
        let window = try #require(view.window)
        for type in [NSEvent.EventType.keyDown, .keyUp] {
            try host.checkIsolation()
            let event = try #require(
                NSEvent.keyEvent(
                    with: type, location: .zero, modifierFlags: flags,
                    timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                    context: nil, characters: text, charactersIgnoringModifiers: text,
                    isARepeat: false, keyCode: code))
            try #require(event.window === window && window.firstResponder === view)
            window.sendEvent(event)
            try host.checkIsolation()
        }
    }
}
