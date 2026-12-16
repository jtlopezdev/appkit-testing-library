import AppKit
import AppKitTesting
import Testing

// Opt in only in the test target, after reviewing these synchronous handlers.
// A real tracking loop or gesture recognizer needs an interactive test.
extension RemoveTagButton: LocalMouseEventTarget {}

@Test(arguments: [false, true]) @MainActor
func releasingOutsideCancelsRemoval(evenlySpaced: Bool) throws {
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
    let outside = NSPoint(x: 150, y: 40)
    if evenlySpaced {
        // Visit intermediate positions that change the button's armed state.
        try button.exactlyOne().sendLinearDrag(to: outside, steps: 5)
    } else {
        try button.exactlyOne().sendMouseSequence(draggingThrough: [outside])
    }
    #expect(remove.draggedInside == evenlySpaced)
    #expect(remove.cancellations == 1)
    let afterCancel = try host.byRole(.staticText).read()
    #expect(afterCancel.value == "Pinned")
    try button.exactlyOne().sendMouseSequence()
    let afterRemoval = try host.byRole(.staticText).read()
    #expect(afterRemoval.value == "Removed")
    #expect(remove.cancellations == 1)
    try host.checkIsolation()
}

private final class RemoveTagButton: NSView {
    var onRemove: (() -> Void)?
    private(set) var draggedInside = false
    private(set) var cancellations = 0
    private var armed = false

    override func mouseDown(with event: NSEvent) {
        armed = bounds.contains(convert(event.locationInWindow, from: nil))
    }

    override func mouseDragged(with event: NSEvent) {
        armed = bounds.contains(convert(event.locationInWindow, from: nil))
        if armed { draggedInside = true }
    }

    override func mouseUp(with event: NSEvent) {
        defer { armed = false }
        if armed && bounds.contains(convert(event.locationInWindow, from: nil)) {
            onRemove?()
        } else {
            cancellations += 1
        }
    }

    override func accessibilityPerformPress() -> Bool {
        onRemove?()
        return true
    }
}

// Test a view that reads NSEvent.clickCount itself. A view using
// NSClickGestureRecognizer needs a visible test to recognize the gesture.
@Test @MainActor
func commandClickPinsAndDoubleClickOpensTheTag() throws {
    let root = NSView()
    let tag = TagButton(frame: NSRect(x: 20, y: 20, width: 100, height: 36))
    tag.setAccessibilityElement(true)
    tag.setAccessibilityRole(.button)
    tag.setAccessibilityLabel("Swift")
    tag.setAccessibilityEnabled(true)
    let status = NSTextField(labelWithString: "Ready")
    status.frame = NSRect(x: 140, y: 24, width: 200, height: 24)
    tag.show = { status.stringValue = $0 }
    root.addSubview(tag)
    root.addSubview(status)
    let host = try AppKitHost(root)
    defer { host.close() }

    let button = host.byRole(.button, name: "Swift")
    try button.exactlyOne().sendMouseSequence(modifiers: .command)
    let afterClick = try host.byRole(.staticText).read()
    #expect(afterClick.value == "Pinned Swift")
    try button.exactlyOne().sendDoubleClick()
    let afterDoubleClick = try host.byRole(.staticText).read()
    #expect(afterDoubleClick.value == "Opened Swift once")
    try host.checkIsolation()
}

private final class TagButton: NSView, LocalMouseEventTarget {
    var show: ((String) -> Void)?
    private var armed = false
    private var opened = 0

    override func mouseDown(with event: NSEvent) {
        armed = bounds.contains(convert(event.locationInWindow, from: nil))
    }

    override func mouseUp(with event: NSEvent) {
        defer { armed = false }
        guard armed && bounds.contains(convert(event.locationInWindow, from: nil)) else { return }
        if event.modifierFlags.contains(.command) {
            show?("Pinned Swift")
        } else if event.clickCount == 2 {
            opened += 1
            show?(opened == 1 ? "Opened Swift once" : "Opened Swift \(opened) times")
        } else {
            show?("Selected Swift")
        }
    }
}
