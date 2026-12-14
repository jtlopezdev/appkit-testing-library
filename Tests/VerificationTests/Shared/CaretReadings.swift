import CoreGraphics
import Foundation

struct CaretEdit: Codable {
    var offset: Int
    var value: String
    var end: Int
}

/// Refusal and absence of an observation are different outcomes.
enum CaretDecision: Codable {
    case accepted(CaretEdit)
    case refused
}

struct LocalPlacement: Codable {
    var id: String
    var exact: CaretEdit
    var guarded: CaretDecision
}

/// Measurements exported by the reference window. The UI test also reads
/// the value through the target control's own accessibility interface.
struct ClickReading: Codable, Equatable {
    var id: String
    var start: Bool
    var keyWindow: Bool
    var extraWindows: Int
    var width: Double
    var height: Double
    var downs: Int
    var clicks: Int
    var keys: Int
    var point: CGPoint?
    var text: String?
    var selection: NSRange?
    var marked: Bool?

    /// The extra window may close. No other observed change may accompany it.
    func canResume(from blocked: Self) -> Bool {
        guard blocked.extraWindows > 0, extraWindows == 0 else { return false }
        var original = blocked
        original.extraWindows = 0
        guard original == self else { return false }
        if let text, let before = original.text {
            return text.utf16.elementsEqual(before.utf16)
        }
        return true
    }
}

struct VisiblePlacement: Codable {
    var before: ClickReading
    var clicked: ClickReading
    var edited: ClickReading
    var initialValue: String
    var clickedValue: String
    var editedValue: String
    var waitingForClick: ClickReading?
    var waitingForKey: ClickReading?
}
