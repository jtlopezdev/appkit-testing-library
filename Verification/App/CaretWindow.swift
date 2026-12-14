import AppKit

/// The experiment measures events reaching the application. It does not
/// intercept a click or implement a mouse handler on the text control.
final class CaretWindow: NSWindow {
    let pane: CaretPane
    private var downs = 0
    private var clicks = 0
    private var keys = 0
    private var point: NSPoint?

    init(_ layout: CaretLayout) {
        pane = CaretPane(layout)
        super.init(contentRect: pane.root.frame, styleMask: [.titled], backing: .buffered, defer: false)
        title = "Insertion"
        isReleasedWhenClosed = false
        contentView = pane.root
        let status = CaretStatus(labelWithString: "Input readings")
        status.source = self
        status.frame = NSRect(x: 84, y: 38, width: 340, height: 18)
        status.setAccessibilityIdentifier("live")
        pane.root.addSubview(status)
        recalculateKeyViewLoop()
        initialFirstResponder = pane.start
        makeFirstResponder(pane.start)
    }

    // Give the external test an observable readiness condition without
    // inspecting any text or controls in another window.
    override func accessibilityIdentifier() -> String {
        guard isKeyWindow else { return "Inactive insertion" }
        if let extra = NSApp.windows.first(where: { $0.isVisible && $0 !== self }) {
            let size = extra.frame.size
            return "Additional window \(size.width) by \(size.height)"
        }
        return "Insertion ready"
    }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .leftMouseDown {
            downs += 1
            clicks = event.clickCount
            point = event.locationInWindow
        }
        if event.type == .keyDown { keys += 1 }
        super.sendEvent(event)
    }

    fileprivate func reading() -> ClickReading {
        let f = pane.target
        var result = ClickReading(
            id: pane.layout.id, start: firstResponder === pane.start, keyWindow: isKeyWindow,
            extraWindows: NSApp.windows.filter { $0.isVisible && $0 !== self }.count,
            width: f.frame.width, height: f.frame.height, downs: downs, clicks: clicks, keys: keys,
            point: point.map { f.convert($0, from: nil) })
        if let editor = pane.editor, firstResponder === editor, editor.selectedRanges.count == 1 {
            result.text = editor.string
            result.selection = editor.selectedRange()
            result.marked = editor.hasMarkedText()
        }
        return result
    }
}

private final class CaretStatus: NSTextField {
    weak var source: CaretWindow?
    override func accessibilityValue() -> String? {
        guard let source else { return nil }
        return try? JSONEncoder().encode(source.reading()).base64EncodedString()
    }
}
