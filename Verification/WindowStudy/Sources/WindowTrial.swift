// SPDX-FileCopyrightText: 2026 AppKitTesting contributors
// SPDX-License-Identifier: MPL-2.0

import AppKit

#if HOSTED
    import AppKitTesting
#endif

// Both executables use the same layout, windows and lifetime checks.
// The independent executable is compiled without the package.
@MainActor
private final class WindowTrial: NSObject {
    enum Condition: String {
        case idle, field, search, mounted, focus, abort, once, twice, sameTurn, serial, nextTurn
        case tab, tabField, tabSearch, tabSerial, tabSameTurn
    }

    // The monitor must not keep a window or its content alive.
    private struct Observation {
        let neighbor: Bool
        weak var window: NSWindow?
        weak var root: NSView?
        weak var field: NSTextField?
    }

    private final class Panel {
        let window: NSWindow
        let root: NSView
        #if HOSTED
            let host: AppKitHost
        #endif

        @MainActor
        init(field: NSTextField? = nil) throws {
            let bounds = NSRect(x: 0, y: 0, width: 300, height: 150)
            root = NSView(frame: bounds)
            #if HOSTED
                host = try AppKitHost(root, size: bounds.size)
                guard let window = root.window else { throw Invalid.missingWindow }
                self.window = window
            #else
                window = NSWindow(contentRect: bounds, styleMask: .titled, backing: .buffered, defer: false)
                window.isReleasedWhenClosed = false
                window.contentView = root
                root.layoutSubtreeIfNeeded()
                window.recalculateKeyViewLoop()
            #endif
            if let field {
                field.frame = NSRect(x: 20, y: 60, width: 240, height: 26)
                field.stringValue = "seed"
                field.setAccessibilityLabel("Title")
                root.addSubview(field)
            }
        }

        @MainActor
        func close() {
            #if HOSTED
                host.close()
            #else
                window.contentViewController = nil
                window.contentView = nil
                window.close()
            #endif
        }

        @MainActor
        func verifyHidden() throws {
            #if HOSTED
                try host.checkIsolation()
            #endif
            guard root.window === window, window.contentView === root,
                !window.isVisible, !window.isKeyWindow, !window.isMainWindow,
                !window.occlusionState.contains(.visible)
            else { throw Invalid.windowState }
        }
    }

    enum Invalid: Error {
        case missingWindow, windowState, wrongField, failedFocus, failedAbort, windowCount, presentation,
            condition
    }

    private var observations: [Observation] = []
    private var tracked = Set<ObjectIdentifier>()
    private var closed = 0
    private var presentations = 0
    private var focused = 0
    private var aborted = 0
    private var tabs = 0

    @objc private func notified(_ note: Notification) {
        if note.name == NSWindow.willCloseNotification {
            guard let window = note.object as? NSWindow else { return }
            if tracked.remove(ObjectIdentifier(window)) != nil { closed += 1 }
        } else if note.name == NSWindow.didChangeOcclusionStateNotification {
            if let window = note.object as? NSWindow, window.occlusionState.contains(.visible) {
                presentations += 1
            }
        } else {
            presentations += 1
        }
    }

    private func opened(field: NSTextField? = nil) throws -> Panel {
        let panel = try Panel(field: field)
        guard tracked.insert(ObjectIdentifier(panel.window)).inserted else { throw Invalid.windowCount }
        observations.append(
            Observation(
                neighbor: field == nil, window: panel.window, root: panel.root,
                field: field))
        try panel.verifyHidden()
        return panel
    }

    private func editor(_ condition: Condition, batch: Int) throws {
        if condition == .idle || (condition == .once && batch > 0)
            || (condition == .twice && batch > 1)
        {
            return
        }
        let field: NSTextField
        switch condition {
        case .field, .tabField: field = NSTextField()
        case .search, .tabSearch:
            let search = NSSearchField()
            search.sendsWholeSearchString = true
            field = search
        default: field = NSComboBox()
        }
        // The wrong kind of field can still accept focus and pass every count.
        let expectsSearch = condition == .search || condition == .tabSearch
        let expectsCombo = !expectsSearch && condition != .field && condition != .tabField
        guard (field is NSSearchField) == expectsSearch, (field is NSComboBox) == expectsCombo
        else { throw Invalid.wrongField }
        let panel = try opened(field: field)
        defer { panel.close() }
        if condition == .mounted { return }
        if [.tab, .tabField, .tabSearch, .tabSerial, .tabSameTurn].contains(condition) {
            let first = NSTextField(string: "")
            first.frame = NSRect(x: 20, y: 100, width: 240, height: 26)
            first.setAccessibilityLabel("Before")
            panel.root.addSubview(first)
            first.nextKeyView = field
            field.nextKeyView = first
            #if HOSTED
                try panel.host.byRole(.textField, name: "Before").exactlyOne().focusForEditing()
            #else
                guard panel.window.makeFirstResponder(first) else { throw Invalid.failedFocus }
            #endif
            guard let initial = first.currentEditor(), initial === panel.window.firstResponder
            else { throw Invalid.failedFocus }
            #if HOSTED
                try panel.host.pressKey(.tab)
            #else
                // The field editor handles Tab on the AppKit-only path.
                initial.insertTab(nil)
            #endif
            guard first.currentEditor() == nil else { throw Invalid.failedFocus }
            tabs += 1
        } else {
            guard panel.window.makeFirstResponder(field) else { throw Invalid.failedFocus }
        }
        guard let input = field.currentEditor(), input === panel.window.firstResponder
        else { throw Invalid.failedFocus }
        focused += 1
        if condition != .focus {
            _ = field.abortEditing()
            guard field.currentEditor() == nil else { throw Invalid.failedAbort }
            aborted += 1
        }
        try panel.verifyHidden()
    }

    private func nextTurn() async {
        await withCheckedContinuation { continuation in
            DispatchQueue.main.async { continuation.resume() }
        }
    }

    private func round(_ condition: Condition, batch: Int) async throws {
        if condition == .serial || condition == .tabSerial {
            for _ in 0..<24 {
                try autoreleasepool { try opened().close() }
            }
            try autoreleasepool { try editor(condition, batch: batch) }
            await nextTurn()
            try await Task.sleep(for: .milliseconds(90))
            return
        }
        // Keep neighbors open through the focus change, then close them
        // before or after the next turn. The editor panel always closes first.
        let others = try autoreleasepool { try (0..<24).map { _ in try opened() } }
        defer { autoreleasepool { for panel in others { panel.close() } } }
        try autoreleasepool { try editor(condition, batch: batch) }
        if condition != .sameTurn && condition != .tabSameTurn {
            await nextTurn()
            if condition != .nextTurn { try await Task.sleep(for: .milliseconds(90)) }
        }
        for panel in others { try panel.verifyHidden() }
    }

    private func report(_ condition: Condition, batch: Int) throws {
        let expectedEditors: Int
        switch condition {
        case .idle: expectedEditors = 0
        case .once: expectedEditors = 1
        case .twice: expectedEditors = min(2, batch)
        default: expectedEditors = batch
        }
        guard closed == observations.count, closed == 24 * batch + expectedEditors, tracked.isEmpty
        else { throw Invalid.windowCount }
        guard presentations == 0 else { throw Invalid.presentation }
        let expectedFocus = condition == .mounted ? 0 : expectedEditors
        guard focused == expectedFocus else { throw Invalid.failedFocus }
        guard aborted == (condition == .focus ? 0 : expectedFocus) else { throw Invalid.failedAbort }
        switch condition {
        case .tab, .tabField, .tabSearch, .tabSerial, .tabSameTurn:
            guard tabs == batch else { throw Invalid.failedFocus }
        default:
            guard tabs == 0 else { throw Invalid.failedFocus }
        }
        autoreleasepool {
            let windows = observations.filter { $0.window != nil }
            let neighbors = windows.filter(\.neighbor).count
            let roots = observations.filter { $0.root != nil }.count
            let fields = observations.filter { $0.field != nil }.count
            print(
                "Batch \(batch)  closed \(closed)  live neighbors \(neighbors)  editor windows \(windows.count - neighbors)  roots \(roots)  target fields \(fields)"
            )
        }
    }

    func run(_ condition: Condition) async throws {
        let center = NotificationCenter.default
        for note in [
            NSWindow.willCloseNotification, NSWindow.didChangeOcclusionStateNotification,
            NSWindow.didBecomeKeyNotification, NSWindow.didBecomeMainNotification,
            NSApplication.didBecomeActiveNotification, NSComboBox.willPopUpNotification,
        ] {
            center.addObserver(self, selector: #selector(notified), name: note, object: nil)
        }
        defer { center.removeObserver(self) }
        _ = NSApplication.shared
        for batch in 0..<4 {
            try await round(condition, batch: batch)
            await nextTurn()
            try await Task.sleep(for: .milliseconds(batch == 3 ? 500 : 60))
            try report(condition, batch: batch + 1)
        }
        guard observations.filter(\.neighbor).count == 96 else { throw Invalid.windowCount }
        #if HOSTED
            let driver = "AppKitHost"
        #else
            let driver = "AppKit"
        #endif
        print("VERIFIED  \(driver) \(condition.rawValue) closed \(closed) windows in 4 batches.")
    }
}

@main
private enum Run {
    @MainActor static func main() async {
        do {
            guard CommandLine.arguments.count == 2,
                let condition = WindowTrial.Condition(rawValue: CommandLine.arguments[1])
            else { throw WindowTrial.Invalid.condition }
            try await WindowTrial().run(condition)
        } catch {
            print("Window study failed with \(error)")
            exit(1)
        }
    }
}
