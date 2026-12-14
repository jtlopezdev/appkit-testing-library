import AppKit
import AppKitTesting
import Testing

// Opt in only in the test target, after reviewing these synchronous handlers.
// A real tracking loop or gesture recognizer needs an interactive test.
extension RemoveTagButton: LocalMouseEventTarget {}

@Test @MainActor
func releasingOutsideCancelsRemoval() throws {
    let root = NSView()
    let status = NSTextField(labelWithString: "Pinned")
    status.frame = NSRect(x: 160, y: 30, width: 120, height: 24)
    let remove = RemoveTagButton(frame: NSRect(x: 20, y: 20, width: 110, height: 40))
    remove.setAccessibilityElement(true)
    remove.setAccessibilityRole(.button)
    remove.setAccessibilityLabel("Remove tag")
    remove.setAccessibilityEnabled(true)
    remove.onRemove = { status.stringValue = "Removed" }
    root.addSubview(status)
    root.addSubview(remove)
    let host = try AppKitHost(root)
    defer { host.close() }

    let button = host.byRole(.button, name: "Remove tag")
    try button.get().sendMouseSequence(draggingThrough: [NSPoint(x: 150, y: 40)])
    #expect(try host.getByRole(.staticText).value == "Pinned")
    try button.get().sendMouseSequence()
    #expect(try host.getByRole(.staticText).value == "Removed")
}

private final class RemoveTagButton: NSView {
    var onRemove: (() -> Void)?
    private var armed = false

    override func mouseDown(with event: NSEvent) {
        armed = bounds.contains(convert(event.locationInWindow, from: nil))
    }

    override func mouseDragged(with event: NSEvent) {
        armed = bounds.contains(convert(event.locationInWindow, from: nil))
    }

    override func mouseUp(with event: NSEvent) {
        defer { armed = false }
        if armed && bounds.contains(convert(event.locationInWindow, from: nil)) { onRemove?() }
    }

    override func accessibilityPerformPress() -> Bool {
        onRemove?()
        return true
    }
}
