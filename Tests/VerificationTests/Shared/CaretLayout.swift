import CoreGraphics
import Foundation

/// The first 25 exposed differences and the next 96 found a line boundary.
/// Preserve each group's order, including the final 72 validation cases.
struct CaretLayout: Sendable {
    enum Control { case field, textKit1, textKit2 }
    enum Typeface { case mono, regular, bold }
    enum Alignment { case left, center, right }

    let id: String
    let control: Control
    let initial: String
    let frame: CGRect
    let typeface: Typeface
    let size: Double
    let alignment: Alignment
    let scroll: Bool

    static let first: [Self] = {
        let long = "abCDEFGHijkLMNOPqrstuvwxyz0123456789"
        func field(
            _ id: String, _ text: String, _ width: Double = 332,
            _ alignment: Alignment = .center, face: Typeface = .mono, scroll: Bool = false
        ) -> Self {
            Self(
                id: id, control: .field, initial: text,
                frame: CGRect(x: 84, y: 112, width: width, height: 28),
                typeface: face, size: 16, alignment: alignment, scroll: scroll)
        }
        func area(_ engine: Control, _ height: Int) -> Self {
            let name = engine == .textKit1 ? "earlier" : "modern"
            return Self(
                id: name + String(height), control: engine, initial: height == 57 ? "one\nab🌙🌙cd\nend" : "MM",
                frame: CGRect(x: 84, y: 112, width: 260, height: height),
                typeface: .mono, size: height == 57 ? 16 : 13, alignment: .center, scroll: false)
        }
        return [
            field("left", "seed", 332, .left), field("center", "abcd"), field("right", "seed", 332, .right),
            field("emoji", "A🌙🌙A"), field("combining", "e\u{301}e\u{301}"),
            field("three", "abc"), field("threeOdd", "abc", 333), field("threeNarrow", "abc", 93),
            field("five", "abcde"), field("nine", "abcdefghi"),
            field("scrollLeft", long, 126, .left, scroll: true),
            field("scrollRight", long, 126, .right, scroll: true),
            field("scrollCenter", long, 126, scroll: true),
            field("rtl", "שלום"), field("mixed", "office שלום"), field("reversed", "שלום office"),
            field("variable", "office test", face: .regular),
            field("narrow", "wide letters", 55, .left, face: .regular, scroll: true), field("empty", ""),
            area(.textKit1, 31), area(.textKit1, 32), area(.textKit2, 31), area(.textKit2, 32),
            area(.textKit1, 57), area(.textKit2, 57),
        ]
    }()

    static let second: [Self] = {
        let samples = [
            "Z", "New", "More to add", "flick", "R🌙R", "e\u{301}cole", "שער יד",
            "repeating notes from June 2025 to May 2026",
        ]
        let fonts: [(Typeface, Double)] = [(.regular, 17), (.mono, 14), (.bold, 13)]
        let heights = [27, 28, 29, 33, 38, 39]
        return (0..<96).map { position in
            let i = (37 * position + 11) % 96
            if i < 48 {
                let scroll = i % 8 == 7
                let (face, size) = fonts[(i / 8) % 3]
                return Self(
                    id: String(i), control: .field, initial: samples[i % 8],
                    frame: CGRect(x: 73, y: 100, width: i >= 24 ? 155 : 156, height: 30),
                    typeface: face, size: size, alignment: scroll ? .left : .center, scroll: scroll)
            }
            let j = i - 48
            let single = (j / 6) % 2 == 0
            let mono = (j / 12) % 2 == 0
            return Self(
                id: String(i), control: j >= 24 ? .textKit2 : .textKit1,
                initial: single ? "Pill" : "six\nTWO\nlast",
                frame: CGRect(x: 52, y: 96, width: single ? 206 : 207, height: heights[j % 6]),
                typeface: mono ? .mono : .regular, size: mono ? 12 : 15, alignment: .center, scroll: false)
        }
    }()

    /// Fixed before testing the added line check. Include a trailing empty
    /// line, uneven line lengths and words in another writing direction.
    static let third: [Self] = {
        let fields = ["WW", "Go bag", "café Δ", "سجل", "🌊Stay🌊", "step 2 · due tomorrow"]
        let notes = ["Code", "abc\nend", "1\nM🌍M\n3", "hint\n"]
        let heights = [26, 32, 35, 42, 47, 58]
        return (0..<72).map { position in
            let i = (29 * position + 5) % 72
            let id = "new-\(i)"
            if i < 24 {
                let large = (i / 6) % 2 == 1
                let scroll = i % 6 == 5
                return Self(
                    id: id, control: .field, initial: fields[i % 6],
                    frame: CGRect(x: 91, y: 114, width: i < 12 ? 169 : 202, height: 31),
                    typeface: large ? .bold : .regular, size: large ? 18 : 14,
                    alignment: scroll ? .right : .center, scroll: scroll)
            }
            let j = (i - 24) % 24
            let regular = (j / 6) % 2 == 0
            return Self(
                id: id, control: i < 48 ? .textKit1 : .textKit2, initial: notes[j / 6],
                frame: CGRect(x: 57, y: 117, width: regular ? 189 : 208, height: heights[j % 6]),
                typeface: regular ? .regular : .bold, size: regular ? 14 : 16, alignment: .center,
                scroll: false)
        }
    }()

    static var all: [Self] { first + second + third }
}
