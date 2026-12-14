import AppKit
import AppKitTesting
import Testing

/// The same plain controls used by the independent placement driver.
/// The two offsets come from the hidden lookup and an actual center click.
struct DirectionalCaretTests {
    struct Example: Sendable {
        let control: CaretLayout.Control
        let text: String
        let width, local, clicked: Int

        init(_ control: CaretLayout.Control, _ text: String, _ width: Int, _ local: Int, _ clicked: Int) {
            self.control = control
            self.text = text
            self.width = width
            self.local = local
            self.clicked = clicked
        }

        var layout: CaretLayout {
            let style: (height: Int, face: CaretLayout.Typeface, size: Double, align: CaretLayout.Alignment) =
                switch width {
                case 229: (21, .regular, 13, .center)
                case 238: (24, .bold, 17, .center)
                case 94: (44, .mono, 14, .left)
                default: (57, .regular, 15, .right)
                }
            return CaretLayout(
                id: "direction", control: control, initial: text,
                frame: CGRect(x: 88, y: 110, width: width, height: control == .field ? 30 : style.height),
                typeface: style.face, size: style.size, alignment: style.align,
                scroll: control == .field && width < 100)
        }
    }

    static let examples = [
        Example(.field, "עברית 23 plan", 229, 8, 6), Example(.field, "حقل A نهاية", 229, 5, 4),
        Example(.field, "עברית 23 plan", 238, 8, 6), Example(.field, "حقل A نهاية", 77, 4, 5),
        Example(.textKit1, "עברית 23 plan", 77, 13, 9), Example(.textKit1, "حقل A نهاية", 77, 11, 6),
        Example(.textKit2, "עברית 23 plan", 229, 8, 6), Example(.textKit2, "עברית 23 plan", 238, 8, 6),
        Example(.textKit2, "עברית 23 plan", 94, 13, 9),
    ]

    @MainActor
    @Test(arguments: examples)
    func oneVisualPositionCanChooseTwoLogicalOffsets(_ example: Example) throws {
        let pane = CaretPane(example.layout)
        let host = try AppKitHost(pane.root, size: pane.root.bounds.size)
        defer { host.close() }
        let window = try #require(pane.root.window)
        try #require(window.makeFirstResponder(pane.start))
        let query = host.byRole(example.control == .field ? .textField : .textArea, name: "Local note")
        let note = try query.get()
        try note.focus(requiringCenterHit: true)
        let editor = try #require(pane.editor)
        let initial = editor.selectedRange()
        let control = pane.target
        let point = NSPoint(x: control.bounds.midX, y: control.bounds.midY)
        try #require(
            editor.characterIndexForInsertion(at: control.convert(point, to: editor)) == example.local)
        try #require(example.local != example.clicked)
        do {
            try note.placeCaretAtCenterIfStable()
            Issue.record("Accepted offset \(example.local) where the click chose \(example.clicked).")
        } catch let failure as AppKitTestError {
            #expect(failure.reason == .notHittable)
        }
        #expect(editor.selectedRange() == initial)
        #expect(try note.textSelection().range == initial)
        #expect(try note.hasFocus() && window.firstResponder === editor)
        #expect(try query.get().value?.utf16.elementsEqual(example.text.utf16) == true)
        if example.control != .field {
            #expect((editor.textLayoutManager != nil) == (example.control == .textKit2))
        }
        try host.checkIsolation()
    }
}
