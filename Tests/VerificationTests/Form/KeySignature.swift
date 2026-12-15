import AppKit

func keySignature(_ event: NSEvent) -> String {
    let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask).rawValue >> 16
    let characters = event.characters?.utf16.map(String.init).joined(separator: "+") ?? "-"
    let ignoring = event.charactersIgnoringModifiers?.utf16.map(String.init).joined(separator: "+") ?? "-"
    return "\(event.keyCode)/\(flags)/\(characters)/\(ignoring)"
}

/// Record the receiver's own view of the event. Keep actual window numbers
/// out of the exported evidence. The expected counts live in the contracts.
@MainActor
final class InputWindows {
    private let label = NSTextField(labelWithString: "0 matched, 0 missing, 0 different")
    private var matched = 0
    private var missing = 0
    private var different = 0

    init(in root: NSView, y: CGFloat) {
        label.frame = NSRect(x: 24, y: y, width: 450, height: 20)
        label.setAccessibilityIdentifier("inputWindows")
        root.addSubview(label)
    }

    func record(_ event: NSEvent, at receiver: NSView) {
        if let expected = receiver.window, let observed = event.window, event.windowNumber > 0 {
            if expected === observed && expected.windowNumber == event.windowNumber {
                matched += 1
            } else {
                different += 1
            }
        } else {
            missing += 1
        }
        label.stringValue = "\(matched) matched, \(missing) missing, \(different) different"
    }
}
