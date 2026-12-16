import AppKit
import AppKitTesting
import Testing

@MainActor
struct StableCaretTests {
    @Test(arguments: ["abc", "abcde", "abcdefghi"])
    func aCharacterStraddlingTheCenterDoesNotReceiveAnArbitraryCaret(_ text: String) throws {
        let field = NSTextField(string: text)
        field.font = .monospacedSystemFont(ofSize: 16, weight: .regular)
        field.alignment = .center
        let host = try AppKitHost(field, size: NSSize(width: 332, height: 28))
        defer { host.close() }
        let item = try host.byRole(.textField).exactlyOne()
        try item.focusForEditing(requiringCenterHit: true)
        let editor = try #require(field.currentEditor() as? NSTextView)
        let midpoint = field.convert(NSPoint(x: 166, y: 14), to: editor)
        let left = editor.characterIndexForInsertion(at: NSPoint(x: midpoint.x - 0.5, y: midpoint.y))
        let right = editor.characterIndexForInsertion(at: NSPoint(x: midpoint.x + 0.5, y: midpoint.y))
        try #require(left == text.count / 2 && right == left + 1)
        let selection = editor.selectedRange()
        expectFailure(.notHittable) { try item.placeCaretAtCenter(requiringStableIndex: true) }
        #expect(editor.selectedRange() == selection)
        #expect(try item.textSelection().range == selection)
        #expect(try item.hasFocusNow())
        #expect(try host.byRole(.textField).read().value == text)
        try host.checkIsolation()
    }

    @Test(arguments: [false, true], [0.0, 0.5])
    func theLineEdgeCanChangeTheIndexInEitherEngine(modern: Bool, shift: Double) throws {
        let text = NSTextView(usingTextLayoutManager: modern)
        text.isRichText = false
        text.isVerticallyResizable = false
        text.textContainer?.widthTracksTextView = true
        text.font = .monospacedSystemFont(ofSize: 13, weight: .regular)
        text.string = "MM"
        text.alignment = .center
        let host = try AppKitHost(text, size: NSSize(width: 260, height: 48))
        defer { host.close() }
        let item = try host.byRole(.textArea).exactlyOne()
        try item.focusForEditing(requiringCenterHit: true)
        let window = try #require(text.window)
        let line = text.firstRect(forCharacterRange: NSRange(location: 0, length: 2), actualRange: nil)
        let local = text.convert(window.convertFromScreen(line), from: nil)
        try #require(local.height > 1)
        try host.resize(to: NSSize(width: 260, height: 2 * (local.maxY - shift)))
        let center = text.bounds.midY
        try #require(text.characterIndexForInsertion(at: NSPoint(x: 130, y: center - 0.5)) == 1)
        try #require(text.characterIndexForInsertion(at: NSPoint(x: 130, y: center + 0.5)) == 2)
        text.setSelectedRange(NSRange(location: 0, length: 2))
        expectFailure(.notHittable) { try item.placeCaretAtCenter(requiringStableIndex: true) }
        #expect(try item.textSelection().text == "MM")
        #expect(try item.hasFocusNow())
        #expect((text.textLayoutManager != nil) == modern)
        try host.checkIsolation()
    }

    @Test(arguments: [
        "Aא", "بX", "מספר 23", "שורה ٢٣", "رقم 34", "رقم ١٢",
        "\u{2066}left\u{2069}", "mark\u{200F}", "mark\u{200E}", "\u{061C}letter",
    ])
    func embeddedDirectionsCanBeAmbiguousAwayFromACharacterEdge(_ value: String) throws {
        let field = NSTextField(string: value)
        field.alignment = .left
        let host = try AppKitHost(field, size: NSSize(width: 332, height: 28))
        defer { host.close() }
        let item = try host.byRole(.textField).exactlyOne()
        try item.focusForEditing(requiringCenterHit: true)
        let editor = try #require(field.currentEditor() as? NSTextView)
        let original = editor.selectedRange()
        expectFailure(.notHittable) { try item.placeCaretAtCenter(requiringStableIndex: true) }
        #expect(try item.textSelection().range == original)
        #expect(try item.hasFocusNow() && field.currentEditor() === editor)
        #expect(try host.byRole(.textField).read().value?.utf16.elementsEqual(value.utf16) == true)
        try host.checkIsolation()
    }

    @Test(arguments: ["שלום", "سجل", "ID 23", "café", "月末"])
    func aSingleDirectionCanStillUseAStableCaret(_ value: String) throws {
        let field = NSTextField(string: value)
        field.alignment = .left
        let host = try AppKitHost(field, size: NSSize(width: 332, height: 28))
        defer { host.close() }
        let item = try host.byRole(.textField).exactlyOne()
        try item.placeCaretAtCenter(requiringStableIndex: true)
        let editor = try #require(field.currentEditor() as? NSTextView)
        let point = field.convert(NSPoint(x: 166, y: 14), to: editor)
        let index = editor.characterIndexForInsertion(at: point)
        #expect(try item.textSelection().range == NSRange(location: index, length: 0))
        #expect(try item.hasFocusNow())
        #expect(try host.byRole(.textField).read().value == value)
        try host.checkIsolation()
    }

    @Test(arguments: [false, true], [false, true])
    func theEditorCanPointInsideADevanagariCluster(textView: Bool, stable: Bool) throws {
        let value = "हिन्दी गीत"
        let view: NSView
        let height: Int
        if textView {
            let area = NSTextView(usingTextLayoutManager: true)
            area.isRichText = false
            area.isVerticallyResizable = false
            area.textContainer?.widthTracksTextView = true
            area.font = .systemFont(ofSize: 15)
            area.string = value
            area.alignment = .center
            view = area
            height = 22
        } else {
            let field = NSTextField(string: value)
            field.font = .systemFont(ofSize: 15)
            field.alignment = .center
            view = field
            height = 31
        }
        view.frame = NSRect(x: 64, y: 108, width: 191, height: height)
        try checkInvalidIndex(in: view, value: value, offset: 4, stable: stable)
    }

    @Test(arguments: [false, true])
    func aRightAlignedFieldCanPointBetweenSurrogates(stable: Bool) throws {
        let value = "שלום🌙"
        let field = NSTextField(string: value)
        field.usesSingleLineMode = true
        field.cell?.wraps = false
        field.cell?.isScrollable = true
        field.font = .monospacedSystemFont(ofSize: 13, weight: .regular)
        field.alignment = .right
        field.frame = NSRect(x: 64, y: 108, width: 87, height: 31)
        try checkInvalidIndex(in: field, value: value, offset: 5, stable: stable)
    }

    private func checkInvalidIndex(in view: NSView, value: String, offset: Int, stable: Bool) throws {
        let root = NSView()
        root.addSubview(view)
        let host = try AppKitHost(root, size: NSSize(width: 500, height: 240))
        defer { host.close() }
        let query = host.byRole(view is NSTextField ? .textField : .textArea)
        let item = try query.exactlyOne()
        try item.focusForEditing(requiringCenterHit: true)
        let editor = try #require(
            (view as? NSTextField)?.currentEditor() as? NSTextView ?? view as? NSTextView)
        let center = NSPoint(x: view.bounds.midX, y: view.bounds.midY)
        let native = editor.characterIndexForInsertion(at: view.convert(center, to: editor))
        try #require(native == offset)
        let boundary = value.utf16.index(value.utf16.startIndex, offsetBy: native)
        try #require(boundary.samePosition(in: value) == nil)
        let before = editor.selectedRange()
        expectFailure(.rejected) {
            try item.placeCaretAtCenter(requiringStableIndex: stable)
        }
        #expect(editor.selectedRange() == before)
        #expect(try item.textSelection().range == before)
        #expect(editor.string.utf16.elementsEqual(value.utf16))
        #expect(try query.read().value?.utf16.elementsEqual(value.utf16) == true)
        #expect(try item.hasFocusNow())
        try host.checkIsolation()
    }

    private func centeredNote(_ value: String, modern: Bool = false) -> NSTextView {
        let area = NSTextView(usingTextLayoutManager: modern)
        area.isRichText = false
        area.isVerticallyResizable = false
        area.textContainer?.widthTracksTextView = true
        area.font = .boldSystemFont(ofSize: 16)
        area.string = value
        area.alignment = .center
        return area
    }

    @Test(arguments: [42, 47, 58])
    func aTrailingBlankLineCanReportNineStableIndicesAndStillMissTheClick(_ height: Int) throws {
        let area = centeredNote("hint\n")
        let host = try AppKitHost(area, size: NSSize(width: 208, height: height))
        defer { host.close() }
        let item = try host.byRole(.textArea).exactlyOne()
        try item.focusForEditing(requiringCenterHit: true)
        let window = try #require(area.window)
        let end = NSRange(location: 5, length: 0)
        let rect = area.firstRect(forCharacterRange: end, actualRange: nil)
        let line = area.convert(window.convertFromScreen(rect), from: nil)
        for dx: CGFloat in [-0.5, 0, 0.5] {
            for dy: CGFloat in [-0.5, 0, 0.5] {
                let point = NSPoint(x: area.bounds.midX + dx, y: area.bounds.midY + dy)
                try #require(point.y >= line.minY && point.y < line.maxY)
                try #require(area.characterIndexForInsertion(at: point) == 5)
            }
        }
        // In all three visible layouts the click inserted x inside "hint".
        area.setSelectedRange(NSRange(location: 0, length: 2))
        expectFailure(.notHittable) { try item.placeCaretAtCenter(requiringStableIndex: true) }
        #expect(try item.textSelection().text == "hi")
        #expect(try host.byRole(.textArea).read().value == "hint\n")
        #expect(window.firstResponder === area && area.textLayoutManager == nil)
        try host.checkIsolation()
    }

    @Test(arguments: ["\n", "\r", "\r\n", "\u{2028}", "\u{2029}"], [30, 46])
    func distinguishTheLastLineFromThePositionAfterItsBreak(ending: String, height: Int) throws {
        let value = "hint" + ending
        let area = centeredNote(value)
        let host = try AppKitHost(area, size: NSSize(width: 208, height: height))
        defer { host.close() }
        let item = try host.byRole(.textArea).exactlyOne()
        try item.focusForEditing(requiringCenterHit: true)
        area.setSelectedRange(NSRange(location: 1, length: 2))
        if height == 30 {
            try item.placeCaretAtCenter(requiringStableIndex: true)
            #expect(try item.textSelection().range == NSRange(location: 2, length: 0))
            try host.typePrintableASCII("x")
            let expected = "hixnt" + ending
            #expect(try host.byRole(.textArea).read().value?.utf16.elementsEqual(expected.utf16) == true)
        } else {
            let center = NSPoint(x: area.bounds.midX, y: area.bounds.midY)
            try #require(area.characterIndexForInsertion(at: center) == value.utf16.count)
            expectFailure(.notHittable) { try item.placeCaretAtCenter(requiringStableIndex: true) }
            #expect(try item.textSelection().text == "in")
            #expect(try host.byRole(.textArea).read().value?.utf16.elementsEqual(value.utf16) == true)
        }
        #expect(try item.hasFocusNow())
        try host.checkIsolation()
    }

    @Test(arguments: [false, true])
    func theBlankLineBetweenTwoBreaksCanStillTakeAnEdit(_ modern: Bool) throws {
        let area = centeredNote("unit\n\n", modern: modern)
        let host = try AppKitHost(area, size: NSSize(width: 208, height: 46))
        defer { host.close() }
        let item = try host.byRole(.textArea).exactlyOne()
        try item.placeCaretAtCenter(requiringStableIndex: true)
        #expect(try item.textSelection().range == NSRange(location: 5, length: 0))
        try host.typePrintableASCII("x")
        #expect(try host.byRole(.textArea).read().value == "unit\nx\n")
        #expect(try item.hasFocusNow() && (area.textLayoutManager != nil) == modern)
        try host.checkIsolation()
    }

    @Test(arguments: [false, true], [12, 15])
    func nineEqualIndicesBelowTheLastLineCannotPredictAClick(_ modern: Bool, size: Int) throws {
        let text = NSTextView(usingTextLayoutManager: modern)
        text.isRichText = false
        text.isVerticallyResizable = false
        text.textContainer?.widthTracksTextView = true
        text.font = size == 12 ? .monospacedSystemFont(ofSize: 12, weight: .regular) : .systemFont(ofSize: 15)
        text.string = "Pill"
        text.alignment = .center
        let host = try AppKitHost(text, size: NSSize(width: 206, height: 38))
        defer { host.close() }
        let item = try host.byRole(.textArea).exactlyOne()
        try item.focusForEditing(requiringCenterHit: true)
        let window = try #require(text.window)
        let end = NSRange(location: 4, length: 0)
        let rect = text.firstRect(forCharacterRange: end, actualRange: nil)
        let line = text.convert(window.convertFromScreen(rect), from: nil)
        let center = NSPoint(x: text.bounds.midX, y: text.bounds.midY)
        try #require(center.y - 0.5 > line.maxY && line.height > 0)
        for dx: CGFloat in [-0.5, 0, 0.5] {
            for dy: CGFloat in [-0.5, 0, 0.5] {
                let p = NSPoint(x: center.x + dx, y: center.y + dy)
                try #require(text.characterIndexForInsertion(at: p) == 4)
            }
        }
        let onLine = NSPoint(x: center.x, y: line.midY)
        try #require(text.characterIndexForInsertion(at: onLine) < 4)
        let original = NSRange(location: 0, length: 2)
        text.setSelectedRange(original)
        expectFailure(.notHittable) { try item.placeCaretAtCenter(requiringStableIndex: true) }
        #expect(text.selectedRange() == original)
        #expect(try item.textSelection().text == "Pi")
        #expect(text.string == "Pill" && window.firstResponder === text)
        #expect((text.textLayoutManager != nil) == modern)
        try host.checkIsolation()
    }
}

extension StableCaretTests {
    @Test(arguments: [false, true], [false, true])
    func neutralEmojiCanPutTheCenterBetweenSurrogates(textView: Bool, stable: Bool) throws {
        let value = "🌙🌙"
        let font = NSFont.monospacedSystemFont(ofSize: 16, weight: .regular)
        let input: NSView
        if textView {
            let text = NSTextView(usingTextLayoutManager: true)
            text.isRichText = false
            text.isVerticallyResizable = false
            text.textContainer?.widthTracksTextView = true
            text.font = font
            text.string = value
            text.baseWritingDirection = .rightToLeft
            text.alignment = .center
            input = text
        } else {
            let field = NSTextField(string: value)
            field.font = font
            field.baseWritingDirection = .rightToLeft
            field.alignment = .center
            input = field
        }
        input.frame = NSRect(x: 47, y: 40, width: 242, height: textView ? 24 : 32)
        try checkInvalidIndex(in: input, value: value, offset: 3, stable: stable)
    }
}
