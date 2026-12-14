import AppKit

/// Counts the pointer route independently of the control's action.
final class CountedButton: NSButton {
    weak var counter: NSTextField?

    override func mouseDown(with event: NSEvent) {
        counter?.integerValue += 1
        super.mouseDown(with: event)
    }
}
