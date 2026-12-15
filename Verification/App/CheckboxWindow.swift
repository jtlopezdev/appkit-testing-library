import AppKit

/// Observe window delivery independently of target actions. The fixture does
/// not implement tracking and all events continue through ordinary dispatch.
final class ButtonWindow<State: Codable>: NSWindow {
    private let pane: NSView
    private let read: (NSPoint) -> State?
    private var downs = 0
    private var ups = 0
    private var down: NSPoint?
    private var single = false
    private var receipt: ButtonReceipt<State>?

    private init(
        _ pane: NSView, title: String, witness: String, read: @escaping (NSPoint) -> State?
    ) {
        self.pane = pane
        self.read = read
        super.init(contentRect: pane.frame, styleMask: [.titled], backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        self.title = title
        contentView = pane
        let status = ButtonStatus(labelWithString: "Click readings")
        status.frame = NSRect(x: 12, y: pane.bounds.height - 28, width: 390, height: 20)
        status.setAccessibilityIdentifier(witness)
        status.read = { [weak self] in
            guard let receipt = self?.receipt else { return nil }
            return try? JSONEncoder().encode(receipt).base64EncodedString()
        }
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
        guard let down, let result = read(point) else { return }
        receipt = ButtonReceipt(
            button: result, down: down, up: point, downs: downs, ups: ups,
            singleClick: single && event.clickCount == 1, ready: ready)
    }
}

extension ButtonWindow where State == CheckboxReading {
    convenience init(_ group: CheckboxGroup) {
        let pane = CheckboxPane(group)
        self.init(pane, title: "Checkboxes", witness: "checkboxReceipt") { point in
            let row = pane.buttons.firstIndex { $0.frame.contains(point) }
            return row.map(pane.reading)
        }
    }
}

extension ButtonWindow where State == FittedResult {
    convenience init(_ group: FittedGroup) {
        let pane = FittedPane(group)
        self.init(pane, title: "Fitted", witness: "fittedReceipt") { point in
            let row = pane.controls.firstIndex { NSMouseInRect(point, $0.frame, pane.isFlipped) }
            let result = pane.result
            return row == result.recipient ? result : nil
        }
    }
}

private final class ButtonStatus: NSTextField {
    var read: (() -> String?)?
    override func accessibilityValue() -> String? { read?() }
}
