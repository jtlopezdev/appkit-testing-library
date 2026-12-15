import AppKit

/// Observe window delivery independently of target actions. The fixture does
/// not implement tracking and all events continue through ordinary dispatch.
final class CheckboxWindow: NSWindow {
    private let pane: CheckboxPane
    private var downs = 0
    private var ups = 0
    private var down: NSPoint?
    private var single = false
    private(set) var receipt: CheckboxReceipt?

    init(_ group: CheckboxGroup) {
        pane = CheckboxPane(group)
        super.init(contentRect: pane.frame, styleMask: [.titled], backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        title = "Checkboxes"
        contentView = pane
        let status = CheckboxStatus(labelWithString: "Click readings")
        status.source = self
        status.frame = NSRect(x: 12, y: 496, width: 390, height: 20)
        status.setAccessibilityIdentifier("checkboxReceipt")
        pane.addSubview(status)
    }

    private var ready: Bool {
        isKeyWindow && !NSApp.windows.contains { $0.isVisible && $0 !== self }
    }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .leftMouseDown {
            downs += 1
            down = pane.convert(event.locationInWindow, from: nil)
            single = event.clickCount == 1 && ready
            receipt = nil
        }
        super.sendEvent(event)
        guard event.type == .leftMouseUp else { return }
        ups += 1
        let point = pane.convert(event.locationInWindow, from: nil)
        guard let down, let row = pane.buttons.firstIndex(where: { $0.frame.contains(point) }) else { return }
        receipt = CheckboxReceipt(
            button: pane.reading(row), down: down, up: point, downs: downs, ups: ups,
            singleClick: single && event.clickCount == 1, ready: ready)
    }
}

private final class CheckboxStatus: NSTextField {
    weak var source: CheckboxWindow?
    override func accessibilityValue() -> String? {
        guard let receipt = source?.receipt else { return nil }
        return try? JSONEncoder().encode(receipt).base64EncodedString()
    }
}
