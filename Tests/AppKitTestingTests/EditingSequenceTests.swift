import AppKit
import AppKitTesting
import Testing

/// Fixed seeds, one edit per step. Short sequences keep a single line within
/// the viewport. Every step compares exact bytes and the active editor itself.
@MainActor
struct EditingSequenceTests {
    @Test func compareLiveEditorsWithIndependentUnicodeEdits() async throws {
        let start = ContinuousClock.now
        let extended = ProcessInfo.processInfo.environment["APPKIT_TESTING_STRESS"] == "1"
        let navigationSeeds: Range<UInt64> = 2000..<2064
        var seeds: [UInt64] = [27, 42, 24680, 0xbeef, 0xfacade, 0x123456]
        if extended {
            seeds.append(contentsOf: 1000..<1250)
            seeds.append(contentsOf: navigationSeeds)
        }
        try #require(Set(seeds).count == seeds.count)
        let modes = extended ? [true, false] : [true]
        var count = 0
        for includeNumericPad in modes {
            for kind in EditorKind.allCases {
                for seed in seeds {
                    try await exercise(
                        kind, includeNumericPad: includeNumericPad, seed: seed,
                        withJumps: navigationSeeds.contains(seed), steps: 150)
                    count += 150
                }
            }
        }
        let elapsed = start.duration(to: .now)
        #expect(count == (extended ? 288_000 : 2700))
        print("MEASURE  \(count) verified edits and selections across three editor types in \(elapsed)")
    }

    private enum EditorKind: CaseIterable {
        case field, search, textView
    }

    private func exercise(
        _ kind: EditorKind, includeNumericPad: Bool, seed: UInt64, withJumps: Bool, steps: Int
    ) async throws {
        let view: NSView =
            switch kind {
            case .field: NSTextField(string: "")
            case .search: NSSearchField(string: "")
            case .textView: NSTextView()
            }
        // The model moves left toward the beginning, even on a line containing
        // only a digit or an emoji. Set the direction before the field editor loads.
        (view as? NSTextField)?.baseWritingDirection = .leftToRight
        (view as? NSTextView)?.baseWritingDirection = .leftToRight
        let host = try AppKitHost(view, size: NSSize(width: 1200, height: 100))
        defer { host.close() }
        host.arrowKeysIncludeNumericPad = includeNumericPad
        let field = host.byRole(kind == .textView ? .textArea : .textField)
        try field.exactlyOne().focus()
        let editor = try #require(
            (view as? NSTextView) ?? (view as? NSControl)?.currentEditor() as? NSTextView)
        editor.isAutomaticSpellingCorrectionEnabled = false
        editor.isAutomaticTextReplacementEnabled = false
        editor.isAutomaticQuoteSubstitutionEnabled = false
        var model = EditModel(seed: seed, search: kind == .search, withJumps: withJumps)
        for step in 1...steps {
            let input = model.next()
            try apply(input, to: host)
            let observed = try field.exactlyOne()
            let selection = try observed.textSelection
            let matches =
                observed.atLookup.isFocused && view.window?.firstResponder === editor
                && editor.string.utf8.elementsEqual(model.value.utf8)
                && observed.atLookup.value?.utf8.elementsEqual(model.value.utf8) == true
                && editor.selectedRange() == model.utf16 && selection.range == model.utf16
                && selection.text.utf8.elementsEqual(model.selected.utf8)
            try #require(
                matches,
                "\(kind), numericPad=\(includeNumericPad), seed \(seed), step \(step), \(input), expected \(model.utf16), got \(selection.range)"
            )
            if step.isMultiple(of: 25) { await Task.yield() }
        }
        try host.checkIsolation()
    }
}

// A deterministic one-line editor model. Positions are Character boundaries.
// No AppKit calls or AX results enter the choice of the next edit.
private struct EditModel {
    enum Input: CustomStringConvertible {
        case type(String)
        case commit(String)
        case move(Int, extending: Bool)
        case jump(Int, extending: Bool, vertical: Bool)
        case remove(backward: Bool)

        var description: String {
            switch self {
            case .type(let text): "type \(text)"
            case .commit(let text): "commit \(text)"
            case .move(let step, let extending): "move \(step), extend \(extending)"
            case .jump(let step, let extending, let vertical):
                "jump \(step), extend \(extending), vertical \(vertical)"
            case .remove(let backward): "delete backward \(backward)"
            }
        }
    }

    private var random: UInt64
    private let search: Bool
    private let withJumps: Bool
    private var text: [Character] = []
    private var anchor = 0
    private var head = 0
    private var range: Range<Int> { min(anchor, head)..<max(anchor, head) }
    var value: String { String(text) }
    var selected: String { String(text[range]) }
    var utf16: NSRange {
        NSRange(location: String(text[..<range.lowerBound]).utf16.count, length: selected.utf16.count)
    }

    init(seed: UInt64, search: Bool, withJumps: Bool) {
        self.search = search
        random = seed
        self.withJumps = withJumps
    }

    private mutating func choose(_ upperBound: Int) -> Int {
        random = random &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        return Int((random >> 32) % UInt64(upperBound))
    }

    mutating func next() -> Input {
        var direction = choose(2) == 0 ? -1 : 1
        if head == 0 { direction = 1 }
        if head == text.count { direction = -1 }
        let choices = ["🌙", "冬", "é", "e\u{301}", "🧑‍💻", "🇮🇹"]
        let printable = ["x", "B", "7", "!"]
        let input: Input
        switch text.isEmpty ? choose(4) : choose(withJumps ? 12 : 10) {
        case 0, 1: input = .type(printable[choose(printable.count)])
        case 2, 3: input = .commit(choices[choose(choices.count)])
        case 4, 5, 6, 7:
            let extend = choose(3) > 0
            if !extend && !range.isEmpty {
                head = direction == -1 ? range.lowerBound : range.upperBound
            } else {
                head = max(0, min(text.count, head + direction))
            }
            if !extend { anchor = head }
            return .move(direction, extending: extend)
        case 10, 11:
            let extend = choose(2) == 1
            let vertical = choose(2) == 1
            let input = Input.jump(direction, extending: extend, vertical: vertical)
            // In a stock search field Command-Down leaves selection alone.
            if search && vertical && direction > 0 && !extend { return input }
            // Jumping back to the anchor collapses a range. Jumping past
            // the anchor extends it from the opposite edge.
            let farEdge = direction == -1 ? range.upperBound : range.lowerBound
            head = direction == -1 ? 0 : text.count
            anchor = extend && anchor != head ? farEdge : head
            return input
        default:
            if range.isEmpty {
                let target = head + direction
                if target >= 0 && target <= text.count { head = target }
            }
            let start = range.lowerBound
            text.removeSubrange(range)
            anchor = start
            head = start
            return .remove(backward: direction < 0)
        }
        switch input {
        case .type(let s), .commit(let s):
            let start = range.lowerBound
            text.replaceSubrange(range, with: s)
            anchor = start + s.count
            head = anchor
        default: break
        }
        return input
    }
}

@MainActor
private func apply(_ input: EditModel.Input, to host: AppKitHost) throws {
    switch input {
    case .type(let s): try host.typePrintableASCII(s)
    case .commit(let s): try host.insertText(s)
    case .move(let direction, let extending):
        try host.pressKey(direction == -1 ? .leftArrow : .rightArrow, modifiers: extending ? .shift : [])
    case .jump(let direction, let extending, let vertical):
        let first: AppKitHost.Key = vertical ? .upArrow : .leftArrow
        let last: AppKitHost.Key = vertical ? .downArrow : .rightArrow
        try host.pressKey(
            direction == -1 ? first : last, modifiers: extending ? [.command, .shift] : .command)
    case .remove(let backward): try host.pressKey(backward ? .delete : .forwardDelete)
    }
}
