import AppKit
import AppKitTesting
import Testing

@Suite(.serialized)
@MainActor
struct HostTests {
    @Test func mountsControllerAndDetachesItExactlyOnce() throws {
        let controller = TestController()
        let host = try AppKitHost(controller, size: .init(width: 500, height: 320))
        let window = try #require(controller.view.window)
        #expect(window.contentViewController === controller)
        #expect(controller.view.bounds.size == NSSize(width: 500, height: 320))
        try host.checkIsolation()
        _ = try host.byRole(.button, name: "Continue").exactlyOne()
        host.close()
        host.close()
        #expect(controller.view.window == nil)
        #expect(window.contentViewController == nil)
        expectFailure(.closed) { _ = try host.byRole(.button).exactlyOne() }
    }

    @Test func releasesFixtureOnThrowWithoutExplicitClose() throws {
        let view = NSView()
        enum Interrupted: Error { case earlyExit }
        func failingTest() throws {
            let host = try AppKitHost(view)
            try host.checkIsolation()
            throw Interrupted.earlyExit
        }
        #expect(throws: Interrupted.earlyExit) { try failingTest() }
        #expect(view.window == nil)
    }

    @Test func rejectsInvalidFramesAndAlreadyMountedViewsWithoutMovingThem() throws {
        let view = NSView()
        for width in [CGFloat.zero, -1, .infinity, .nan] {
            expectFailure(.invalidHost) { _ = try AppKitHost(view, size: .init(width: width, height: 100)) }
        }
        let parent = NSView()
        parent.addSubview(view)
        expectFailure(.invalidHost) { _ = try AppKitHost(view) }
        #expect(view.superview === parent)
        let host = try AppKitHost(parent)
        defer { host.close() }
        expectFailure(.invalidHost) { _ = try AppKitHost(parent) }
        try host.checkIsolation()
    }

    @Test func borrowsAnExistingHiddenWindowWithoutReparentingOrClosing() throws {
        let window = makeWindow()
        defer { window.close() }
        let controller = TestController()
        window.contentViewController = controller
        let host = try AppKitHost(window: window)
        _ = try host.byRole(.button, name: "Continue").exactlyOne()
        #expect(try host.byRole(.button).all().count == 1)
        host.close()
        #expect(window.contentViewController === controller)
        #expect(window.contentView === controller.view)
        #expect(!window.isVisible)
        expectFailure(.closed) { try host.checkIsolation() }
    }

    @Test func replacingTheBorrowedContentInvalidatesTheHost() throws {
        let window = makeWindow()
        defer { window.close() }
        let host = try AppKitHost(window: window)
        window.contentView = NSView()
        expectFailure(.invalidHost) { _ = try host.snapshot() }
        host.close()
    }

    @Test func recordsAndRejectsAttemptsToPresentAnOwnedWindow() throws {
        let attempts: [(NSWindow) -> Void] = [
            { $0.makeKeyAndOrderFront(nil) },
            { $0.orderFront(nil) },
            { $0.orderFrontRegardless() },
            { $0.order(.above, relativeTo: 0) },
            { $0.order(.below, relativeTo: 0) },
            { $0.makeMain() },
            { $0.makeKey() },
        ]
        for attempt in attempts {
            let view = NSView()
            let host = try AppKitHost(view)
            defer { host.close() }
            let window = try #require(view.window)
            attempt(window)
            #expect(!window.isVisible)
            #expect(!window.isKeyWindow)
            #expect(!window.isMainWindow)
            expectFailure(.isolation) { try host.checkIsolation() }
            expectFailure(.isolation) { _ = try host.debugTree() }
        }
    }

    @Test func separateHostsNeverCrossScopes() throws {
        let a = try AppKitHost(NSButton(title: "Save", target: nil, action: nil))
        defer { a.close() }
        let b = try AppKitHost(NSButton(title: "Save", target: nil, action: nil))
        defer { b.close() }
        let foreign = try a.byRole(.button).exactlyOne()
        expectFailure(.stale) { _ = try b.byRole(.button, within: foreign).atMostOne() }
    }
}

@MainActor
func makeWindow() -> NSWindow {
    _ = NSApplication.shared
    let window = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 460, height: 340),
        styleMask: [.titled, .closable], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    return window
}

@MainActor
private final class TestController: NSViewController {
    override func loadView() {
        view = NSView()
        view.addSubview(NSButton(title: "Continue", target: nil, action: nil))
    }
}

extension HostTests {
    @Test func aNewWindowBuildsTheKeyLoopBeforeKeyboardNavigation() throws {
        let root = NSView()
        let first = NSTextField(string: "")
        let second = NSTextField(string: "")
        let third = NSTextField(string: "")
        for (index, field) in [first, second, third].enumerated() {
            field.setAccessibilityLabel("Field \(index)")
            field.frame = NSRect(x: 10, y: 190 - index * 50, width: 180, height: 24)
            root.addSubview(field)
        }
        // An incomplete loop before the window is loaded. A first presentation
        // without an initialFirstResponder establishes a geometric loop.
        first.nextKeyView = second
        second.nextKeyView = first
        let host = try AppKitHost(root)
        defer { host.close() }
        try host.byRole(.textField, name: "Field 0").exactlyOne().focus()
        try host.pressKey(.tab, modifiers: .shift)
        try host.typePrintableASCII("x")
        #expect(try host.byRole(.textField, name: "Field 2").read().value == "x")
        #expect(try host.byRole(.textField, name: "Field 1").read().value == "")
    }

    @Test func aBorrowedWindowKeepsItsOwnersKeyLoop() throws {
        let window = makeWindow()
        defer { window.close() }
        let first = NSTextField(string: "")
        let second = NSTextField(string: "")
        let third = NSTextField(string: "")
        for (index, field) in [first, second, third].enumerated() {
            field.setAccessibilityLabel("Field \(index)")
            field.frame = NSRect(x: 10, y: 190 - index * 50, width: 180, height: 24)
            window.contentView?.addSubview(field)
        }
        first.nextKeyView = second
        second.nextKeyView = first
        let host = try AppKitHost(window: window)
        defer { host.close() }
        try host.byRole(.textField, name: "Field 0").exactlyOne().focus()
        try host.pressKey(.tab, modifiers: .shift)
        try host.typePrintableASCII("x")
        #expect(try host.byRole(.textField, name: "Field 1").read().value == "x")
        #expect(try host.byRole(.textField, name: "Field 2").read().value == "")
    }
}
