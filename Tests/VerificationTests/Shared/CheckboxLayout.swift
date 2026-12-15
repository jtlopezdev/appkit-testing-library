import CoreGraphics

/// These dimensions are inputs, independent of the runtime's answer to a
/// hit test. The midpoint approaches the tracking edge in quarter points.
struct CheckboxGroup: Sendable {
    enum Style: String, Sendable { case regular, small, tall, smallTall }

    let title: String
    let style: Style
    let rightToLeft: Bool
    let widths: [CGFloat]
    let paired: Bool

    var id: String {
        "\(title)-\(style.rawValue)-\(rightToLeft ? "rtl" : "ltr")" + (paired ? "-pair" : "")
    }
    var small: Bool { style == .small || style == .smallTall }
    private var tall: Bool { style == .tall || style == .smallTall }

    private init(_ title: String, _ style: Style, _ rtl: Bool, _ fitted: CGFloat, _ edge: CGFloat) {
        self.title = title
        self.style = style
        rightToLeft = rtl
        paired = false
        let offsets: [CGFloat] = [-5, -3, -2, -1, -0.5, 0, 0.5, 1, 1.5, 2, 3, 5]
        widths = [fitted] + offsets.map { edge + $0 } + [3 * fitted.rounded(.up) + 12]
    }

    // Seven widths repeated on the same panel with an adjacent overlay.
    private init(_ title: String, _ style: Style, overlayEdge: CGFloat) {
        self.title = title
        self.style = style
        rightToLeft = false
        paired = true
        let offsets: [CGFloat] = [-4.5, -2.5, -1.5, -0.5, 0.5, 1.5, 2.5]
        let samples = offsets.map { overlayEdge + $0 }
        widths = samples + samples
    }

    func overlay(_ row: Int) -> CGRect? {
        guard paired, row >= widths.count / 2 else { return nil }
        let box = frame(row)
        // Leave the midpoint clear. Cover the nearer whole point.
        let left = box.midX.rounded() < box.midX
        return CGRect(
            x: box.midX + (left ? -85.125 : 0.125), y: box.minY, width: 85, height: box.height)
    }

    func identifier(_ row: Int) -> String { "\(id)-\(row)" }

    func frame(_ row: Int) -> CGRect {
        CGRect(
            x: tall ? 14.5 : 14, y: CGFloat(16 + row * 34),
            width: widths[row], height: tall ? 30 : small ? 14 : 16)
    }

    // Keep both the examples that exposed the problem and the second set
    // with displaced, taller controls. Each row gets one click.
    static let all: [Self] = [
        Self("Pin", .regular, false, 41, 81), Self("Alerts", .regular, false, 57.5, 114),
        Self("Application", .regular, false, 90, 179), Self("Pin", .regular, true, 41, 82),
        Self("Alerts", .regular, true, 57.5, 115), Self("Application", .regular, true, 90, 180),
        Self("Pin", .small, false, 34.5, 68), Self("Alerts", .small, false, 49, 97),
        Self("Application", .small, false, 77, 153), Self("Pin", .small, true, 34.5, 69),
        Self("Alerts", .small, true, 49, 98), Self("Application", .small, true, 77, 154),
        Self("Save", .tall, false, 51.5, 102), Self("Feed", .tall, false, 52, 103),
        Self("Archive", .tall, false, 67.5, 134), Self("Save", .tall, true, 51.5, 103),
        Self("Feed", .tall, true, 52, 104), Self("Archive", .tall, true, 67.5, 135),
        Self("Feed", .smallTall, false, 44, 87), Self("Home", .smallTall, false, 49, 97),
        Self("Archive", .smallTall, false, 57.5, 114), Self("Home", .smallTall, true, 49, 98),
        Self("Limit", .smallTall, true, 44, 88), Self("Links", .smallTall, true, 45.5, 91),
        Self("Pin", .regular, overlayEdge: 81), Self("Alerts", .regular, overlayEdge: 114),
        Self("Application", .regular, overlayEdge: 179), Self("Pin", .small, overlayEdge: 68),
        Self("Alerts", .small, overlayEdge: 97), Self("Application", .small, overlayEdge: 153),
        Self("Pin", .tall, overlayEdge: 81), Self("Alerts", .tall, overlayEdge: 114),
        Self("Application", .tall, overlayEdge: 179), Self("Pin", .smallTall, overlayEdge: 68),
        Self("Alerts", .smallTall, overlayEdge: 97), Self("Application", .smallTall, overlayEdge: 153),
    ]
}

/// State reported by the button, its owner and the observer of its action.
struct CheckboxReading: Codable, Equatable {
    var id: String
    var frame: CGRect
    /// The accessible rectangle in the pane, independent of the native frame.
    var accessibilityFrame: CGRect
    var state: Int
    var actions: Int
    var overlay: CGRect?
    var overlayDowns = 0
    var overlayUps = 0
}

struct LocalCheckbox: Codable {
    var ordinary: CheckboxReading
    var strict: CheckboxReading
    var centerHit: Bool
    var accepted: Bool
}

typealias CheckboxReceipt = ButtonReceipt<CheckboxReading>

struct ButtonReceipt<State: Codable>: Codable {
    var button: State
    var down: CGPoint
    var up: CGPoint
    var downs: Int
    var ups: Int
    var singleClick: Bool
    var ready: Bool
}

struct VisibleCheckbox: Codable {
    var id: String
    var title: String
    /// XCUITest's screen rectangle converted to the pane's coordinates.
    var frame: CGRect
    var before: String?
    var after: String?
    var receipt: CheckboxReceipt
}
