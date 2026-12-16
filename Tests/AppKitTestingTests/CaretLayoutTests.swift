import AppKit
import AppKitTesting
import Testing

/// Two identical runs centered on a single line give an expected insertion
/// index independent of the host's hit test and NSTextView layout query.
@MainActor
struct CaretLayoutTests {
    enum Input: CaseIterable { case field, textKit1, textKit2 }

    @Test(arguments: Input.allCases)
    func centeredPairsKeepWholeCharactersThroughInsertionAndReplacement(_ input: Input) async throws {
        let stress = ProcessInfo.processInfo.environment["APPKIT_TESTING_STRESS"] == "1"
        let samples = ["M", "e\u{301}", "冬", "🌙", "👩🏽‍💻", "🇨🇦", "אב", "با"]
        let widths: [Int] = stress ? [148, 179, 242, 303, 360] : [242]
        let sizes: [CGFloat] = stress ? [13, 16, 20] : [16]
        var edits = 0
        for width in widths {
            for size in sizes {
                for half in samples {
                    try exercise(input, width: width, fontSize: size, half: half)
                    edits += 2
                }
                await Task.yield()
            }
        }
        #expect(edits == (stress ? 240 : 16))
        if stress { print("MEASURE  \(input) checked \(edits) centered insertion and replacement edits") }
    }

    private func exercise(_ input: Input, width: Int, fontSize: CGFloat, half: String) throws {
        let original = half + half
        // Give neutral samples like a pair of moons a fixed paragraph direction.
        let direction: NSWritingDirection = ["אב", "با"].contains(half) ? .rightToLeft : .leftToRight
        let panel = FlippedPanel(frame: NSRect(x: 32, y: 58, width: width + 40, height: 90))
        let frame = NSRect(x: 15, y: 18, width: width, height: input == .field ? 32 : 24)
        let font = NSFont.monospacedSystemFont(ofSize: fontSize, weight: .regular)
        let field: NSTextField?
        let area: NSTextView?
        switch input {
        case .field:
            let control = NSTextField(string: original)
            control.frame = frame
            control.font = font
            control.baseWritingDirection = direction
            control.alignment = .center
            panel.addSubview(control)
            field = control
            area = nil
        case .textKit1, .textKit2:
            let text = NSTextView(usingTextLayoutManager: input == .textKit2)
            text.isRichText = false
            text.isVerticallyResizable = false
            text.textContainer?.widthTracksTextView = true
            text.font = font
            text.string = original
            text.baseWritingDirection = direction
            text.alignment = .center
            text.frame = frame
            panel.addSubview(text)
            field = nil
            area = text
        }
        let root = NSView()
        root.addSubview(panel)
        let host = try AppKitHost(root)
        defer { host.close() }
        let query = host.byRole(input == .field ? .textField : .textArea)
        let item = try query.exactlyOne()
        try item.placeCaretAtCenter()
        let editor = try #require(area ?? field?.currentEditor() as? NSTextView)
        if let area { try #require(area.frame == frame) }
        func check(_ value: String, _ range: NSRange) throws {
            let current = try query.exactlyOne()
            let selection = try item.textSelection()
            let expected = (value as NSString).substring(with: range)
            let matches =
                current.atLookup.isFocused && editor.window?.firstResponder === editor
                && selection.range == range && editor.selectedRange() == range
                && selection.text.utf8.elementsEqual(expected.utf8)
                && editor.string.utf8.elementsEqual(value.utf8)
                && current.atLookup.value?.utf8.elementsEqual(value.utf8) == true
            try #require(
                matches,
                "\(input) \(width) pt, \(fontSize) pt, \(half), expected \(value) at \(range), got \(editor.string) at \(editor.selectedRange())"
            )
            if let area { #expect((area.textLayoutManager != nil) == (input == .textKit2)) }
            try host.checkIsolation()
        }
        let middle = half.utf16.count
        try check(original, NSRange(location: middle, length: 0))
        try host.typePrintableASCII("q")
        let inserted = half + "q" + half
        try check(inserted, NSRange(location: middle + 1, length: 0))
        try item.selectAllText()
        try check(inserted, NSRange(location: 0, length: inserted.utf16.count))
        try host.insertText("🌙")
        try check("🌙", NSRange(location: 2, length: 0))
        #expect(item.atLookup.value?.utf8.elementsEqual(original.utf8) == true)
    }
}

private final class FlippedPanel: NSView {
    override var isFlipped: Bool { true }
}
extension CaretLayoutTests {
    @Test(arguments: [false, true])
    func aCenterBelowTheLineFollowsTheActualLayoutEngine(_ modern: Bool) throws {
        for height in [24, 28, 30, 31, 32, 34, 38, 48, 64, 80] {
            let editor = NSTextView(usingTextLayoutManager: modern)
            editor.isRichText = false
            editor.isVerticallyResizable = false
            editor.textContainer?.widthTracksTextView = true
            editor.font = .monospacedSystemFont(ofSize: 13, weight: .regular)
            editor.string = "MM"
            editor.alignment = .center
            let host = try AppKitHost(editor, size: NSSize(width: 148, height: height))
            defer { host.close() }
            let item = try host.byRole(.textArea).exactlyOne()
            try item.placeCaretAtCenter()
            let window = try #require(editor.window)
            let rect = editor.firstRect(forCharacterRange: NSRange(location: 0, length: 2), actualRange: nil)
            let local = editor.convert(window.convertFromScreen(rect), from: nil)
            let caret = editor.selectedRange()
            // The center may fall below the type even when the entire
            // string is visible. Use the measured line box as a separate oracle.
            try #require(editor.bounds.height == CGFloat(height))
            try #require(local.minX < editor.bounds.midX && local.maxX > editor.bounds.midX)
            try #require(local.minY == 0 && local.height > 0)
            let inside = editor.bounds.midY < local.maxY
            #expect(caret == NSRange(location: inside ? 1 : 2, length: 0))
            #expect((editor.textLayoutManager != nil) == modern)
            #expect(caret == (try item.textSelection()).range)
            try host.typePrintableASCII("x")
            #expect(editor.string == (inside ? "MxM" : "MMx"))
            try host.checkIsolation()
        }
    }
}
