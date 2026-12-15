import AppKit
import AppKitTesting
import Testing

@MainActor
struct WindowEventTests {
    private let size = NSSize(width: 380, height: 180)

    private func window(_ view: NSView, deferred: Bool = false) -> EventWindow {
        _ = NSApplication.shared
        let window = EventWindow(
            contentRect: NSRect(origin: .zero, size: size), styleMask: .titled, backing: .buffered,
            defer: deferred)
        window.isReleasedWhenClosed = false
        window.contentView = view
        return window
    }

    @Test(arguments: [false, true])
    func typingRequiresEventsThatIdentifyTheBorrowedWindow(deferred: Bool) throws {
        let text = EventEditor()
        let w = window(text, deferred: deferred)
        defer { w.close() }
        let host = try AppKitHost(window: w)
        defer { host.close() }
        try #require(w.makeFirstResponder(text))
        if w.windowNumber > 0 {
            try host.typeText("ab")
            #expect(text.phases == [.keyDown, .keyUp, .keyDown, .keyUp])
            #expect(text.string == "ab")
        } else {
            // A real NSTextView can insert the text even with no event window.
            expectFailure(.rejected) { try host.typeText("ab") }
            #expect(text.phases.isEmpty && text.string.isEmpty)
            try host.insertText("é")
            #expect(text.string == "é")
        }
        #expect(text.mismatches == 0)
        #expect(w.firstResponder === text)
        try host.checkIsolation()
    }

    enum Route: CaseIterable { case text, editing, shortcut }

    private func send(_ route: Route, to host: AppKitHost) throws {
        switch route {
        case .text: try host.typeText("ab")
        case .editing: try host.pressKey(.leftArrow)
        case .shortcut: _ = try host.performKeyEquivalent(.return)
        }
    }

    @Test(arguments: Route.allCases)
    func anEventIdentifyingAnotherWindowNeverReachesTheEditor(_ route: Route) throws {
        let text = EventEditor()
        let remote = EventEditor()
        let w = window(text)
        let other = window(remote)
        defer {
            w.substitute = nil
            w.close()
            other.close()
        }
        let host = try AppKitHost(window: w)
        let second = try AppKitHost(window: other)
        defer {
            host.close()
            second.close()
        }
        try #require(w.makeFirstResponder(text) && other.makeFirstResponder(remote))
        w.substitute = other.windowNumber
        expectFailure(.isolation) { try send(route, to: host) }
        #expect(text.phases.isEmpty && text.string.isEmpty)
        #expect(remote.phases.isEmpty && remote.string.isEmpty)
        #expect(w.firstResponder === text && other.firstResponder === remote)
        try host.checkIsolation()
        try second.checkIsolation()
    }

    @Test func aWindowChangeAfterKeyDownStopsTheReleaseAndTheRestOfTheString() throws {
        let text = EventEditor()
        let w = window(text)
        let other = window(NSView())
        defer {
            w.substitute = nil
            w.close()
            other.close()
        }
        let host = try AppKitHost(window: w)
        defer { host.close() }
        try #require(w.makeFirstResponder(text))
        let number = other.windowNumber
        text.afterDown = { [weak w] in w?.substitute = number }
        expectFailure(.isolation) { try host.typeText("ab") }
        #expect(text.phases == [.keyDown])
        #expect(text.string == "a" && text.mismatches == 0)
        #expect(w.firstResponder === text)
        try host.checkIsolation()
    }

    @Test(arguments: Route.allCases)
    func constructingAnEventCanTransferFocus(_ route: Route) throws {
        let root = NSView(frame: NSRect(origin: .zero, size: size))
        let first = EventEditor(frame: NSRect(x: 10, y: 10, width: 150, height: 140))
        let second = EventEditor(frame: NSRect(x: 180, y: 10, width: 150, height: 140))
        root.addSubview(first)
        root.addSubview(second)
        let w = window(root)
        defer { w.close() }
        let host = try AppKitHost(window: w)
        defer { host.close() }
        try #require(w.makeFirstResponder(first))
        w.onNumber = { [weak w] in _ = w?.makeFirstResponder(second) }
        expectFailure(.noFocus) { try send(route, to: host) }
        #expect(w.firstResponder === second)
        #expect(first.phases.isEmpty && first.string.isEmpty)
        #expect(second.phases.isEmpty && second.string.isEmpty)
        try host.checkIsolation()
    }

    @Test(arguments: [false, true])
    func buttonShortcutsCannotCarryAnEventForAnUnrelatedWindow(command: Bool) throws {
        let button = EventButton(title: "Save", target: nil, action: nil)
        button.keyEquivalent = command ? "s" : "\r"
        button.keyEquivalentModifierMask = command ? [.command] : []
        let other = window(NSView())
        let w = window(button)
        defer {
            w.substitute = nil
            w.close()
            other.close()
        }
        let host = try AppKitHost(window: w)
        defer { host.close() }
        let save = try host.getByRole(.button, name: "Save")
        w.substitute = other.windowNumber
        expectFailure(.isolation) {
            if command {
                _ = try save.performKeyEquivalent(command: "s")
            } else {
                _ = try save.performKeyEquivalent(.return)
            }
        }
        #expect(button.received == 0)
        try host.checkIsolation()
    }

    @Test(arguments: [false, true])
    func theSharedEditorCannotChangeClientsWhileMakingAKeyEvent(disable: Bool) throws {
        let root = NSView(frame: NSRect(origin: .zero, size: size))
        let from = NSTextField(frame: NSRect(x: 10, y: 100, width: 120, height: 28))
        let to = NSTextField(frame: NSRect(x: 10, y: 50, width: 120, height: 28))
        root.addSubview(from)
        root.addSubview(to)
        let w = window(root)
        defer { w.close() }
        let host = try AppKitHost(window: w)
        defer { host.close() }
        try #require(w.makeFirstResponder(from))
        let editor = try #require(from.currentEditor())
        w.onNumber = { [weak w] in
            if disable { from.isEnabled = false } else { _ = w?.makeFirstResponder(to) }
        }
        expectFailure(disable ? .disabled : .noFocus) { try host.typeText("a") }
        if disable {
            #expect(!from.isEnabled)
        } else {
            #expect(to.currentEditor() === editor && w.firstResponder === editor)
        }
        #expect(editor.string.isEmpty && from.stringValue.isEmpty && to.stringValue.isEmpty)
        try host.checkIsolation()
    }

    @Test func aCoverInstalledWhenBuildingTheFirstEventPreventsBothClicks() throws {
        let root = NSView(frame: NSRect(origin: .zero, size: size))
        let button = MouseButton(frame: NSRect(x: 20, y: 30, width: 140, height: 60))
        root.addSubview(button)
        let w = window(root)
        defer { w.close() }
        let host = try AppKitHost(window: w)
        defer { host.close() }
        let clear = try host.getByRole(.button, name: "Clear")
        let cover = NSView(frame: button.frame)
        w.onNumber = { root.addSubview(cover) }
        expectFailure(.notHittable) { try clear.sendDoubleClick() }
        #expect(cover.superview === root && button.events.isEmpty && button.actions == 0)
        try host.checkIsolation()
    }

    @Test(arguments: [true, false])
    func theWindowNumberReadCannotRerouteANativeShortcut(change: Bool) throws {
        let first = ShortcutDestination()
        let second = ShortcutDestination()
        let button = NSButton(title: "Save", target: first, action: #selector(ShortcutDestination.record))
        button.keyEquivalent = "\r"
        let w = window(button)
        defer { w.close() }
        let host = try AppKitHost(window: w)
        defer { host.close() }
        let save = try host.getByRole(.button, name: "Save")
        if change {
            w.onNumber = { button.target = second }
            expectFailure(.stale) { _ = try save.performKeyEquivalent(.return) }
            #expect(button.target === second && first.count == 0)
        } else {
            let accepted = try save.performKeyEquivalent(.return)
            #expect(accepted && first.count == 1)
        }
        #expect(second.count == 0)
        try host.checkIsolation()
    }

    @Test(arguments: 0...2)
    func constructingAMouseEventCanDisableItsReceiver(after delivered: Int) throws {
        let root = NSView(frame: NSRect(origin: .zero, size: size))
        let button = MouseButton(frame: NSRect(x: 20, y: 30, width: 140, height: 60))
        root.addSubview(button)
        let w = window(root)
        defer { w.close() }
        let host = try AppKitHost(window: w)
        defer { host.close() }
        let clear = try host.getByRole(.button, name: "Clear")
        func arm() {
            w.onNumber = { [weak button] in button?.setAccessibilityEnabled(false) }
        }
        if delivered == 0 { arm() }
        button.didReceive = { _ in if button.events.count == delivered { arm() } }
        defer { button.didReceive = nil }
        expectFailure(.disabled) {
            try clear.sendMouseSequence(draggingThrough: [NSPoint(x: 75, y: 60)])
        }
        #expect(!button.isAccessibilityEnabled())
        #expect(button.events.count == delivered)
        #expect(button.actions == 0)
        try host.checkIsolation()
    }
}

private final class EventWindow: NSWindow {
    var onNumber: (() -> Void)?
    var substitute: Int?

    override var windowNumber: Int {
        let change = onNumber
        onNumber = nil
        change?()
        return substitute ?? super.windowNumber
    }
}

private final class EventEditor: NSTextView {
    var phases: [NSEvent.EventType] = []
    var mismatches = 0
    var afterDown: (() -> Void)?

    private func record(_ event: NSEvent) {
        phases.append(event.type)
        if event.window !== window { mismatches += 1 }
    }

    override func keyDown(with event: NSEvent) {
        record(event)
        super.keyDown(with: event)
        afterDown?()
    }

    override func keyUp(with event: NSEvent) { record(event) }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        record(event)
        return true
    }
}

private final class ShortcutDestination: NSObject {
    var count = 0
    @objc func record(_ sender: NSButton) { count += 1 }
}

private final class EventButton: NSButton {
    var received = 0
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        received += 1
        return true
    }
}
