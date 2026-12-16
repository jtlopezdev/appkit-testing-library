import AppKit
import AppKitTesting
import Testing

@MainActor
struct ResizeTests {
    @Test func theSameFixtureCanReflowWithoutLosingItsEditingSession() throws {
        let wide = NSSize(width: 560, height: 200)
        let root = NSView(frame: NSRect(origin: .zero, size: wide))
        root.clipsToBounds = true
        let field = NSTextField(frame: NSRect(x: 20, y: 140, width: 180, height: 24))
        field.setAccessibilityLabel("Filter")
        let toggle = NSButton(checkboxWithTitle: "Auto", target: nil, action: nil)
        toggle.frame = NSRect(x: 450, y: 20, width: 90, height: 24)
        toggle.autoresizingMask = [.minXMargin]
        let clipped = NSButton(title: "Details", target: nil, action: nil)
        clipped.frame = NSRect(x: 420, y: 84, width: 110, height: 28)
        for view in [field, toggle, clipped] { root.addSubview(view) }
        let host = try AppKitHost(root, size: wide)
        defer { host.close() }
        let input = try host.byRole(.textField, name: "Filter").exactlyOne()
        let auto = try host.byRole(.checkBox, name: "Auto").exactlyOne()
        let details = try host.byRole(.button, name: "Details").exactlyOne()
        let initial = try auto.geometry()
        try input.focusForEditing()
        try host.typePrintableASCII("a")
        let window = try #require(root.window)
        try host.resize(to: NSSize(width: 300, height: 200))
        #expect(try auto.geometry().frame.minX == 190)
        #expect(try details.geometry().visibleRect.isEmpty)
        expectFailure(.notHittable) { try details.press(requiringCenterHit: true) }
        #expect(try input.hasFocusNow())
        try host.typePrintableASCII("b")
        #expect(field.stringValue == "ab")
        try auto.press(requiringCenterHit: true)
        #expect(toggle.state == .on)
        try host.resize(to: wide)
        #expect(try auto.geometry() == initial)
        #expect(try details.geometry().isCenterHittable)
        #expect(try host.byRole(.checkBox).read().checkState == .on)
        #expect(root.window === window)
        try host.checkIsolation()
    }

    @Test func invalidSizesCannotAlterTheHost() throws {
        let root = NSView()
        let host = try AppKitHost(root)
        let before = root.frame
        for width in [CGFloat.zero, -3, .infinity, .nan, 10_001] {
            let size = NSSize(width: width, height: 150)
            expectFailure(.invalidHost) { try host.resize(to: size) }
            #expect(root.frame == before)
            expectFailure(.invalidHost) { _ = try AppKitHost(NSView(), size: size) }
        }
        // The content fits by itself, but a titled frame would exceed the limit.
        let tall = NSSize(width: 150, height: 10_000)
        expectFailure(.invalidHost) { try host.resize(to: tall) }
        #expect(root.frame == before)
        expectFailure(.invalidHost) { _ = try AppKitHost(NSView(), size: tall) }
        host.close()
        expectFailure(.closed) { try host.resize(to: before.size) }
    }

    @Test func aWindowThatRejectsTheRequestedSizeCannotPassSilently() throws {
        let window = FixedWindow(
            contentRect: NSRect(x: 0, y: 0, width: 450, height: 200),
            styleMask: .titled, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let host = try AppKitHost(window: window)
        defer { host.close() }
        window.locked = true
        expectFailure(.rejected) { try host.resize(to: NSSize(width: 800, height: 320)) }
        try host.checkIsolation()
    }
}

private final class FixedWindow: NSWindow {
    var locked = false

    override func setContentSize(_ size: NSSize) {
        if !locked { super.setContentSize(size) }
    }
}
