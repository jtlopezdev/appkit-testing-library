import AppKit
import AppKitTesting
import Testing

@MainActor
struct ResizeTests {
    @Test func negotiatedSizesKeepMinimumConstraintsAndExactResizingRejectsAdjustment() throws {
        let root = NSView()
        let minimum = NSSize(width: 124, height: 52)
        let width = root.widthAnchor.constraint(greaterThanOrEqualToConstant: minimum.width)
        let height = root.heightAnchor.constraint(greaterThanOrEqualToConstant: minimum.height)
        for constraint in [width, height] {
            constraint.priority = .defaultHigh
            constraint.isActive = true
        }
        let narrow = NSSize(width: 110, height: 150)
        root.setFrameSize(narrow)
        root.layoutSubtreeIfNeeded()
        try #require(root.frame.size == narrow)
        let host = try AppKitHost(root, size: narrow)
        defer { host.close() }
        let window = try #require(root.window)
        // The view can already have grown while its window still clips it.
        func nativeSize() -> NSSize { window.contentRect(forFrameRect: window.frame).size }
        #expect(try host.contentSize == NSSize(width: 124, height: 150))
        #expect(nativeSize() == root.frame.size)
        let short = NSSize(width: 260, height: 50)
        expectFailure(.rejected) { try host.resize(to: short) }
        #expect(nativeSize() == root.frame.size)
        #expect(try host.contentSize == NSSize(width: 260, height: 52))
        for offset in [-1, 0, 1] {
            let request = NSSize(width: 124 + offset, height: 52 + offset)
            let actual = try host.requestContentSize(request)
            #expect(actual == (offset < 0 ? minimum : request))
            #expect(actual == root.frame.size)
            #expect(actual == nativeSize())
            #expect(try host.contentSize == actual)
        }
        try host.resize(to: minimum)
        #expect(width.isActive && height.isActive)
        #expect(width.priority == .defaultHigh && height.priority == .defaultHigh)
        try host.checkIsolation()
    }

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
        let initial = try auto.geometry
        try input.focus()
        try host.typePrintableASCII("a")
        let window = try #require(root.window)
        try host.resize(to: NSSize(width: 300, height: 200))
        #expect(try auto.geometry.frame.minX == 190)
        #expect(try details.geometry.visibleRect.isEmpty)
        expectFailure(.notHittable) { try details.press(requiringCenterHit: true) }
        #expect(try input.isFocused)
        try host.typePrintableASCII("b")
        #expect(field.stringValue == "ab")
        try auto.press(requiringCenterHit: true)
        #expect(toggle.state == .on)
        try host.resize(to: wide)
        #expect(try auto.geometry == initial)
        #expect(try details.geometry.centerHit == .target)
        #expect(try host.byRole(.checkBox).read().checkState == .on)
        #expect(root.window === window)
        try host.checkIsolation()
    }

    @Test func invalidSizesCannotAlterTheHost() throws {
        let root = NSView()
        let host = try AppKitHost(root)
        defer { host.close() }
        let before = root.frame
        for width in [CGFloat.zero, -3, .infinity, .nan, 10_001] {
            let size = NSSize(width: width, height: 150)
            expectFailure(.invalidHost) { try host.resize(to: size) }
            expectFailure(.invalidHost) { _ = try host.requestContentSize(size) }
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
        expectFailure(.closed) { _ = try host.requestContentSize(before.size) }
        expectFailure(.closed) { _ = try host.contentSize }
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
        let requests = window.requests
        let actual = try host.requestContentSize(NSSize(width: 780, height: 300))
        #expect(actual == NSSize(width: 450, height: 200))
        #expect(window.requests == requests + 1)
        expectFailure(.rejected) { try host.resize(to: NSSize(width: 800, height: 320)) }
        #expect(window.requests == requests + 2)
        try host.checkIsolation()
    }
}

private final class FixedWindow: NSWindow {
    var locked = false
    var requests = 0
    var onLayout: (() -> Void)?

    override func layoutIfNeeded() {
        let callback = onLayout
        onLayout = nil
        callback?()
        super.layoutIfNeeded()
    }

    override func setContentSize(_ size: NSSize) {
        requests += 1
        if !locked { super.setContentSize(size) }
    }
}

extension ResizeTests {
    @Test func closingDuringWindowLayoutInvalidatesTheReading() throws {
        let window = FixedWindow(
            contentRect: NSRect(x: 0, y: 0, width: 420, height: 220),
            styleMask: .titled, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let host = try AppKitHost(window: window)
        defer { host.close() }
        window.onLayout = { [weak host] in host?.close() }
        expectFailure(.closed) { _ = try host.contentSize }
    }

    @Test(arguments: [false, true])
    func aFinalFrameReadCanInvalidateTheSizeOrHost(close: Bool) throws {
        let window = FixedWindow(
            contentRect: NSRect(x: 0, y: 0, width: 450, height: 200),
            styleMask: .titled, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let root = FrameCallbackView()
        window.contentView = root
        let host = try AppKitHost(window: window)
        defer { host.close() }
        window.locked = true
        let size = root.frame.size
        root.onFrame = {
            if close {
                host.close()
            } else {
                window.locked = false
                window.setContentSize(NSSize(width: 500, height: 240))
            }
        }
        expectFailure(close ? .closed : .stale) { try host.resize(to: size) }
        if !close { #expect(try host.contentSize == NSSize(width: 500, height: 240)) }
    }
}

private final class FrameCallbackView: NSView {
    var onFrame: (() -> Void)?
    override var frame: NSRect {
        get {
            let original = super.frame
            let callback = onFrame
            onFrame = nil
            callback?()
            return original
        }
        set { super.frame = newValue }
    }
}
