import AppKit
import AppKitTesting
import Testing

@MainActor
struct WindowEventTests {
    private let size = NSSize(width: 380, height: 180)

    @Test func aPreparedReturnCannotCommitThroughAReplacementTarget() throws {
        let original = ShortcutDestination()
        let other = ShortcutDestination()
        let field = NSTextField(string: "draft")
        field.target = original
        field.action = #selector(ShortcutDestination.record(_:))
        let w = window(NSView())
        defer { w.close() }
        w.contentView?.addSubview(field)
        let host = try AppKitHost(window: w)
        defer { host.close() }
        try #require(w.makeFirstResponder(field))
        w.onNumber = { w.onIsolation = { field.target = other } }
        defer {
            w.onNumber = nil
            w.onIsolation = nil
        }
        expectFailure(.stale) { try host.pressKey(.return) }
        #expect(field.target === other)
        #expect(original.count == 0 && other.count == 0)
        try host.checkIsolation()
    }

    @Test(arguments: ["type", "key", "offer", "arrow"])
    func aPreparedEventCannotSwitchClientsDuringTheDeliveryCheck(_ route: String) throws {
        let w = window(NSView())
        defer { w.close() }
        let first = NSTextField(string: "abc")
        let second = NSTextField(string: "def")
        first.setAccessibilityLabel("First")
        second.setAccessibilityLabel("Second")
        w.contentView?.addSubview(first)
        w.contentView?.addSubview(second)
        let host = try AppKitHost(window: w)
        defer { host.close() }
        try host.byRole(.textField, name: "First").exactlyOne().focus()
        let editor = try #require(first.currentEditor())
        w.onNumber = {
            w.onIsolation = { #expect(w.makeFirstResponder(second)) }
        }
        defer {
            w.onNumber = nil
            w.onIsolation = nil
        }
        expectFailure(.noFocus) {
            switch route {
            case "type": try host.typePrintableASCII("x")
            case "key": try host.pressKey(.delete)
            case "offer": _ = try host.performKeyEquivalent(.leftArrow, modifiers: .command)
            default: _ = try host.performWindowKeyEquivalent(commandArrow: .leftArrow)
            }
        }
        #expect(second.currentEditor() === editor)
        #expect(first.stringValue == "abc" && second.stringValue == "def")
    }

    @Test(arguments: [false, true])
    func aBorrowedWindowCannotRenameTheElementDuringEventConstruction(shortcut: Bool) throws {
        let editor = EventEditor()
        editor.setAccessibilityLabel("Body")
        let w = window(editor)
        defer { w.close() }
        let host = try AppKitHost(window: w)
        defer { host.close() }
        let original = try host.textArea("Body")
        try original.focus()
        w.onNumber = { editor.setAccessibilityLabel("Other") }
        expectFailure(.stale) {
            if shortcut {
                try original.verifyWindowDeclines(command: "f") { true }
            } else {
                try original.typePrintableASCII("a")
            }
        }
        #expect(editor.phases.isEmpty)
        #expect(editor.string.isEmpty)
    }

    @Test func aDeclinedWindowOfferLeavesTheCaretAndTextAlone() throws {
        let field = NSTextField(string: "abc")
        field.setAccessibilityLabel("Title")
        let host = try AppKitHost(field)
        defer { host.close() }
        let title = try host.byRole(.textField, name: "Title").exactlyOne()
        try title.focus()
        try host.pressKey(.rightArrow)
        let end = NSRange(location: 3, length: 0)
        try #require(try title.textSelection.range == end)
        #expect(try !host.performWindowKeyEquivalent(commandArrow: .leftArrow))
        #expect(try title.textSelection.range == end)
        #expect(try title.isFocused)
        #expect(field.stringValue == "abc")
    }

    @Test func windowShortcutCannotFollowTheFieldEditorToAnotherClient() throws {
        let w = window(NSView())
        defer { w.close() }
        let first = NSTextField(string: "abc")
        let next = NSTextField(string: "def")
        w.contentView?.addSubview(first)
        w.contentView?.addSubview(next)
        let probe = EventEditor()
        w.contentView?.addSubview(probe)
        let host = try AppKitHost(window: w)
        defer { host.close() }
        first.selectText(nil)
        let editor = try #require(first.currentEditor())
        w.onNumber = { next.selectText(nil) }
        expectFailure(.noFocus) { _ = try host.performWindowKeyEquivalent(commandArrow: .leftArrow) }
        #expect(next.currentEditor() === editor)
        #expect(probe.phases.isEmpty)
    }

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
            try host.typePrintableASCII("ab")
            #expect(text.phases == [.keyDown, .keyUp, .keyDown, .keyUp])
            #expect(text.string == "ab")
        } else {
            // A real NSTextView can insert the text even with no event window.
            expectFailure(.rejected) { try host.typePrintableASCII("ab") }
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
        case .text: try host.typePrintableASCII("ab")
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
        expectFailure(.isolation) { try host.typePrintableASCII("ab") }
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
        let save = try host.byRole(.button, name: "Save").exactlyOne()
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
        expectFailure(disable ? .disabled : .noFocus) { try host.typePrintableASCII("a") }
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
        let clear = try host.byRole(.button, name: "Clear").exactlyOne()
        let cover = NSView(frame: button.frame)
        w.onNumber = { root.addSubview(cover) }
        expectFailure(.notHittable) { try clear.sendMouse(.doubleClick) }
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
        let save = try host.byRole(.button, name: "Save").exactlyOne()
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
        let clear = try host.byRole(.button, name: "Clear").exactlyOne()
        func arm() {
            w.onNumber = { [weak button] in button?.setAccessibilityEnabled(false) }
        }
        if delivered == 0 { arm() }
        button.didReceive = { _ in if button.events.count == delivered { arm() } }
        defer { button.didReceive = nil }
        expectFailure(.disabled) {
            try clear.sendMouse(.drag(through: [NSPoint(x: 75, y: 60)]))
        }
        #expect(!button.isAccessibilityEnabled())
        #expect(button.events.count == delivered)
        #expect(button.actions == 0)
        try host.checkIsolation()
    }

    enum PointerPath: CaseIterable {
        case drag, double

        var phases: [NSEvent.EventType] {
            switch self {
            case .drag: [.leftMouseDown, .leftMouseDragged, .leftMouseUp]
            case .double: [.leftMouseDown, .leftMouseUp, .leftMouseDown, .leftMouseUp]
            }
        }
    }

    @Test(arguments: PointerPath.allCases, [false, true])
    func eachMouseEventMustBelongToTheOriginalWindow(_ path: PointerPath, missing: Bool) throws {
        for delivered in 0...path.phases.count {
            let root = NSView(frame: NSRect(origin: .zero, size: size))
            let button = MouseButton(frame: NSRect(x: 20, y: 30, width: 140, height: 60))
            root.addSubview(button)
            let w = window(root)
            let other = window(NSView())
            let host = try AppKitHost(window: w)
            let second = try AppKitHost(window: other)
            defer {
                button.didReceive = nil
                w.substitute = nil
                host.close()
                second.close()
                w.close()
                other.close()
            }
            let clear = try host.byRole(.button, name: "Clear").exactlyOne()
            let number = missing ? 0 : other.windowNumber
            let original = w.windowNumber
            if delivered == 0 { w.substitute = number }
            button.didReceive = { _ in
                if button.events.count == delivered { w.substitute = number }
            }
            func send() throws {
                switch path {
                case .drag:
                    try clear.sendMouse(.drag(through: [NSPoint(x: 75, y: 60)]))
                case .double:
                    try clear.sendMouse(.doubleClick)
                }
            }
            if delivered == path.phases.count {
                try send()
            } else {
                expectFailure(.rejected) { try send() }
            }
            let received = button.events.map(\.type)
            #expect(received == Array(path.phases.prefix(delivered)))
            #expect(button.events.allSatisfy { $0.window === w && $0.windowNumber == original })
            #expect(button.actions == path.phases.prefix(delivered).filter { $0 == .leftMouseUp }.count)
            #expect(button.doubleActions == (path == .double && delivered == 4 ? 1 : 0))
            #expect(button.presses == 0)
            try host.checkIsolation()
            try second.checkIsolation()
        }
    }

    enum TestWindow: CaseIterable { case same, deferred, foreign, missing }

    @Test(arguments: TestWindow.allCases, [false, true])
    func nativeButtonTrackingNeedsTheHostedWindow(_ kind: TestWindow, customCell: Bool) throws {
        let root = NSView(frame: NSRect(origin: .zero, size: size))
        let target = ShortcutDestination()
        let box = NSButton(title: "Apply", target: nil, action: nil)
        let cell = TrackingCell(textCell: "Apply")
        if customCell {
            cell.test = { _ in true }
            box.cell = cell
        }
        box.target = target
        box.action = #selector(ShortcutDestination.record)
        box.frame = NSRect(x: 14.5, y: 16.5, width: 120, height: 34)
        root.addSubview(box)
        let w = window(root, deferred: kind == .deferred)
        let other = window(NSView())
        defer {
            w.substitute = nil
            other.close()
            w.close()
        }
        let host = try AppKitHost(window: w)
        defer { host.close() }
        let apply = try host.byRole(.button, name: "Apply").exactlyOne()
        let available = (kind == .same || kind == .deferred) && w.windowNumber > 0
        if kind == .foreign { w.substitute = other.windowNumber }
        if kind == .missing { w.substitute = 0 }
        let hit = try apply.geometry.centerHit == .target
        #expect(hit == available)
        if available {
            try apply.press(requiringCenterHit: true)
            #expect(target.count == 1)
            if customCell { #expect(!cell.points.isEmpty) }
        } else {
            expectFailure(.notHittable) { try apply.press(requiringCenterHit: true) }
            #expect(target.count == 0)
            #expect(cell.points.isEmpty)
        }
        try host.checkIsolation()
    }

    @Test(arguments: [0, 1, 2])
    func changingTheCellInWindowNumberStopsTracking(after accepted: Int) throws {
        let root = NSView(frame: NSRect(origin: .zero, size: size))
        let box = NSButton(title: "Apply", target: nil, action: nil)
        let cell = TrackingCell(textCell: "Apply")
        box.cell = cell
        box.frame = NSRect(x: 14.5, y: 16.5, width: 120, height: 34)
        let target = ShortcutDestination()
        box.target = target
        box.action = #selector(ShortcutDestination.record)
        root.addSubview(box)
        let replacement = TrackingCell(textCell: "Apply")
        replacement.test = { _ in true }
        let w = window(root)
        let host = try AppKitHost(window: w)
        defer {
            cell.test = nil
            w.onNumber = nil
            host.close()
            w.close()
        }
        let apply = try host.byRole(.button, name: "Apply").exactlyOne()
        func arm() { w.onNumber = { box.cell = replacement } }
        if accepted == 0 { arm() }
        cell.test = { _ in
            if cell.points.count == accepted { arm() }
            return true
        }
        expectFailure(.notHittable) { try apply.press(requiringCenterHit: true) }
        #expect(box.cell === replacement)
        #expect(cell.points.count == accepted)
        #expect(replacement.points.isEmpty)
        #expect(target.count == 0)
        try host.checkIsolation()
    }

    @Test(arguments: [1, 6])
    func theNextEventCannotConcealMovementDuringTracking(after accepted: Int) throws {
        let panel = TrackingPanel(frame: NSRect(origin: .zero, size: size))
        let cell = TrackingCell(textCell: "Apply")
        // The half-point center gives five probes per pass. Move the button
        // at the first probe of either the initial or the confirming pass.
        let origin = NSPoint(x: 14.5, y: 16.5)
        let box = TrackingButton(frame: NSRect(origin: origin, size: NSSize(width: 100, height: 24)))
        box.cell = cell
        box.reportedShift = .zero
        box.activation = .zero
        cell.activation = .zero
        box.target = panel
        box.action = #selector(TrackingPanel.changed)
        panel.addSubview(box)
        let w = window(panel)
        let host = try AppKitHost(window: w)
        defer {
            cell.test = nil
            w.onNumber = nil
            host.close()
            w.close()
        }
        let apply = try host.byRole(.button, name: "Apply").exactlyOne()
        let responder = w.firstResponder
        let moved = NSPoint(x: 44.5, y: 44.5)
        cell.test = { _ in
            if cell.points.count == accepted {
                box.setFrameOrigin(moved)
                // A callback during the next event would hide that move.
                w.onNumber = { box.setFrameOrigin(origin) }
            }
            return true
        }
        expectFailure(.notHittable) { try apply.press(requiringCenterHit: true) }
        #expect(box.frame.origin == moved)
        #expect(cell.points.count == accepted)
        #expect(panel.actions == 0)
        #expect(box.state == .off)
        w.onNumber = nil
        #expect(try host.byRole(.button, name: "Apply").read().isEnabled)
        #expect(w.firstResponder === responder)
        try host.checkIsolation()
    }

    enum Install: CaseIterable { case windowNumber, cellProbe }

    @Test(arguments: Install.allCases, [0, 1])
    func aCoverDuringTrackingBlocksThePress(_ cause: Install, after accepted: Int) throws {
        let panel = TrackingPanel(frame: NSRect(origin: .zero, size: size))
        let cell = TrackingCell(textCell: "Apply")
        let button = TrackingButton(frame: NSRect(x: 14, y: 16, width: 120, height: 34))
        button.cell = cell
        button.reportedShift = .zero
        button.activation = .zero
        cell.activation = .zero
        button.target = panel
        button.action = #selector(TrackingPanel.changed)
        panel.addSubview(button)
        let cover = NSView(frame: button.frame)
        let w = window(panel)
        let host = try AppKitHost(window: w)
        defer {
            cell.test = nil
            w.onNumber = nil
            host.close()
            w.close()
        }
        let apply = try host.byRole(.button, name: "Apply").exactlyOne()
        func arm() { w.onNumber = { panel.addSubview(cover) } }
        if cause == .windowNumber && accepted == 0 { arm() }
        cell.test = { _ in
            if cause == .cellProbe && cell.points.count == accepted + 1 { panel.addSubview(cover) }
            if cause == .windowNumber && cell.points.count == accepted { arm() }
            return true
        }
        expectFailure(.notHittable) { try apply.press(requiringCenterHit: true) }
        #expect(cover.superview === panel)
        #expect(panel.actions == 0)
        #expect(cell.points.count <= accepted + 1)
        try host.checkIsolation()
    }
}

private final class EventWindow: NSWindow {
    var onNumber: (() -> Void)?
    var onIsolation: (() -> Void)?
    var substitute: Int?

    override var isKeyWindow: Bool {
        let change = onIsolation
        onIsolation = nil
        change?()
        return super.isKeyWindow
    }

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
    @objc func record(_ sender: NSControl) { count += 1 }
}

private final class EventButton: NSButton {
    var received = 0
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        received += 1
        return true
    }
}
