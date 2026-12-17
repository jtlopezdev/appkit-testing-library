import AppKit
import AppKitTesting
import Testing

/// Compare the event path with explicit AppKit editing commands in a separate
/// text view. Check the active layout engine too. Reading layoutManager can
/// silently switch a TextKit 2 view into compatibility mode.
@MainActor
struct DirectionalEditingTests {
    enum Paragraph: String, CaseIterable {
        case english = "Blue waves under the bright morning sun fill the view from our kitchen"
        case hebrew = "אבגד הוזח יכלמ נסעפ צקרש תשרק דוגמה לטקסט ארוך עם מספר משפטים קצרים"
        case arabic = "كتاب على طاولة صغيرة قرب النافذة في غرفة مليئة بالكتب القديمة والجديدة"
    }

    @Test(arguments: Paragraph.allCases, [false, true])
    func compareWrappedTextWithNativeCommands(_ paragraph: Paragraph, textKit2: Bool) throws {
        var offsets: [Int] = []
        for includeNumericPad in [true, false] {
            for width: CGFloat in [169, 254] {
                offsets.append(
                    try exercise(
                        paragraph, textKit2: textKit2, includeNumericPad: includeNumericPad, width: width))
            }
        }
        if ProcessInfo.processInfo.environment["APPKIT_TESTING_STRESS"] == "1" {
            print(
                "WRAP  \(paragraph), TextKit \(textKit2 ? 2 : 1), offsets 169/254 pt for each arrow mode \(offsets)"
            )
        }
    }

    private func exercise(
        _ paragraph: Paragraph, textKit2: Bool, includeNumericPad: Bool, width: CGFloat
    ) throws -> Int {
        let size = NSSize(width: width, height: 650)
        let line = paragraph.rawValue
        let seed = line + "\n🧑‍💻 Unit 17 בית 71 winter e\u{301} 冬\n" + line
        let input = Editor(textKit2: textKit2, seed: seed)
        let direct = Editor(textKit2: textKit2, seed: seed)
        let host = try AppKitHost(input.text, size: size)
        defer { host.close() }
        host.arrowKeysIncludeNumericPad = includeNumericPad
        let locator = host.byRole(.textArea)
        try locator.exactlyOne().focus()

        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: size), styleMask: .titled,
            backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        window.contentView = direct.text
        direct.text.layoutSubtreeIfNeeded()
        try #require(window.makeFirstResponder(direct.text))

        var checks = 0
        func check(_ operation: String) throws {
            checks += 1
            let current = try locator.exactlyOne()
            let selection = try current.textSelection
            let expected = direct.text.string
            let range = direct.text.selectedRange()
            let substring = (expected as NSString).substring(with: range)
            let same =
                input.text.string.utf8.elementsEqual(expected.utf8)
                && current.atLookup.value?.utf8.elementsEqual(expected.utf8) == true
                && selection.range == range && input.text.selectedRange() == range
                && selection.text.utf8.elementsEqual(substring.utf8)
                && input.events == direct.events
            #expect(
                same,
                """
                numericPad=\(includeNumericPad), width \(width), \(operation). Expected \(range) with \(direct.events),
                received \(selection.range) with \(input.events).
                """)
            try #require(current.atLookup.isFocused && window.firstResponder === direct.text)
            try #require((input.text.textLayoutManager != nil) == textKit2)
            try #require((direct.text.textLayoutManager != nil) == textKit2)
            try #require(!window.isVisible && !window.isKeyWindow && !window.isMainWindow)
            try host.checkIsolation()
        }

        func key(_ key: AppKitHost.Key, _ modifiers: NSEvent.ModifierFlags, _ selectors: Selector...) throws {
            input.events = []
            direct.events = []
            try host.pressKey(key, modifiers: modifiers)
            for selector in selectors { direct.text.doCommand(by: selector) }
            try check("\(key) \(modifiers.rawValue)")
        }

        func type(_ letter: String) throws {
            input.events = []
            direct.events = []
            try host.typePrintableASCII(letter)
            direct.text.insertText(letter, replacementRange: NSRange(location: NSNotFound, length: 0))
            try check(letter)
        }

        try key(.upArrow, .command, #selector(NSResponder.moveToBeginningOfDocument(_:)))
        try key(.downArrow, [], #selector(NSResponder.moveDown(_:)))
        let wrapped = input.text.selectedRange().location
        try #require(wrapped > 0 && wrapped < line.utf16.count)
        try key(.downArrow, .shift, #selector(NSResponder.moveDownAndModifySelection(_:)))
        // Each of these single key-downs can dispatch two delegate commands.
        try key(
            .downArrow, .option,
            #selector(NSResponder.moveForward(_:)), #selector(NSResponder.moveToEndOfParagraph(_:)))
        try key(
            .upArrow, .option,
            #selector(NSResponder.moveBackward(_:)), #selector(NSResponder.moveToBeginningOfParagraph(_:)))
        try key(.upArrow, .command, #selector(NSResponder.moveToBeginningOfDocument(_:)))
        if paragraph == .english {
            try key(.rightArrow, [], #selector(NSResponder.moveRight(_:)))
            try key(.rightArrow, .shift, #selector(NSResponder.moveRightAndModifySelection(_:)))
        } else {
            try key(.leftArrow, [], #selector(NSResponder.moveLeft(_:)))
            try key(.leftArrow, .shift, #selector(NSResponder.moveLeftAndModifySelection(_:)))
        }
        let secondLetter = NSRange(location: 1, length: 1)
        try #require(input.text.selectedRange() == secondLetter)
        try type("!")
        try #require(input.events == [.proposed(secondLetter, "!")])
        try #require(input.text.string == seed && input.text.selectedRange() == secondLetter)
        try type("Q")
        try #require(input.events == [.proposed(secondLetter, "Q"), .changed])
        try key(.rightArrow, .option, #selector(NSResponder.moveWordRight(_:)))
        try key(.leftArrow, [.shift, .option], #selector(NSResponder.moveWordLeftAndModifySelection(_:)))
        try key(.forwardDelete, [], #selector(NSResponder.deleteForward(_:)))
        try key(.return, [], #selector(NSResponder.insertNewline(_:)))
        try key(.downArrow, .command, #selector(NSResponder.moveToEndOfDocument(_:)))
        try key(
            .upArrow, [.shift, .command],
            #selector(NSResponder.moveToBeginningOfDocumentAndModifySelection(_:)))
        try type("z")
        #expect(checks == 17)
        #expect(input.text.string == "z")
        return wrapped
    }
}

@MainActor
private final class Editor: NSObject, NSTextViewDelegate {
    enum Event: Equatable, CustomStringConvertible {
        case command(Selector)
        case proposed(NSRange, String?)
        case changed

        var description: String {
            switch self {
            case .command(let selector): NSStringFromSelector(selector)
            case .proposed(let range, let text): "\(range) proposed \(text?.debugDescription ?? "nil")"
            case .changed: "changed"
            }
        }
    }

    let text: NSTextView
    var events: [Event] = []

    init(textKit2: Bool, seed: String) {
        text = NSTextView(usingTextLayoutManager: textKit2)
        super.init()
        text.isRichText = false
        text.isHorizontallyResizable = false
        text.isVerticallyResizable = false
        text.textContainer?.widthTracksTextView = true
        text.textContainer?.heightTracksTextView = true
        text.font = .monospacedSystemFont(ofSize: 14, weight: .regular)
        text.isAutomaticSpellingCorrectionEnabled = false
        text.isAutomaticTextReplacementEnabled = false
        text.isAutomaticQuoteSubstitutionEnabled = false
        text.string = seed
        text.delegate = self
    }

    func textView(_ textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        events.append(.command(selector))
        return false
    }

    func textView(
        _ textView: NSTextView, shouldChangeTextIn range: NSRange, replacementString string: String?
    ) -> Bool {
        events.append(.proposed(range, string))
        return string != "!"
    }

    func textDidChange(_ notification: Notification) { events.append(.changed) }
}
