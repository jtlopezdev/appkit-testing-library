import CoreGraphics

/// The app fits each control to its title. Only the origin is prescribed.
/// Each panel has a single target and action, including the radio group.
struct FittedGroup: Sendable {
    enum Kind: String, CaseIterable, Sendable { case checkbox, radio, push, toggle }
    enum Size: String, CaseIterable, Sendable { case regular, small, mini, large }

    let kind: Kind
    let size: Size
    let rightToLeft: Bool

    static let all = Size.allCases.flatMap { size in
        [false, true].flatMap { rtl in
            Kind.allCases.map { Self(kind: $0, size: size, rightToLeft: rtl) }
        }
    }
    static let titles = [
        "A", "Keep changes", "Save As…", "Zuletzt geöffnet", "Épingler", "Příliš žluťoučký",
        "保存する", "보관하기", "إرسال", "עדכון", "👩🏽‍💻 Work", "Cafe\u{301}",
    ]
    // The last four steps revisit earlier choices on purpose.
    static let steps = Array(titles.indices) + [0, 5, 11, 0]

    var id: String { "\(kind.rawValue)-\(size.rawValue)-\(rightToLeft ? "rtl" : "ltr")" }
    func identifier(_ row: Int) -> String { "\(id)-\(row)" }

    func origin(_ row: Int) -> CGPoint {
        let offset = rightToLeft ? 2 : 0
        return CGPoint(
            x: 24 + CGFloat((row + offset) % 4) / 4,
            y: 14 + CGFloat(row * 46) + CGFloat((row * 3 + offset) % 4) / 4)
    }
}

/// Do not conflate an absent AX value with an empty string on a push button.
enum FittedValue: Codable, Equatable {
    case missing
    case string(String)

    init(_ value: String?) {
        self = value.map(Self.string) ?? .missing
    }
}

struct FittedControl: Codable {
    var id: String
    var name: String
    var before: FittedValue
    var after: FittedValue
}

struct FittedResult: Codable, Equatable {
    var recipient: Int
    var actions: [Int]
    var duringAction: [Int]
    var states: [Int]
    var frames: [CGRect]
    var accessibilityFrames: [CGRect]
}

struct LocalFitted: Codable {
    var control: FittedControl
    var frame: CGRect
    var result: FittedResult
}

struct VisibleFitted: Codable {
    var control: FittedControl
    var frame: CGRect
    var receipt: ButtonReceipt<FittedResult>
}
