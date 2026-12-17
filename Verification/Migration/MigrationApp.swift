// SPDX-FileCopyrightText: 2026 AppKitTesting contributors
// SPDX-License-Identifier: MPL-2.0

import AppKit

@main
@MainActor
final class MigrationApp: NSObject, NSApplicationDelegate {
    private let scenario = ProcessInfo.processInfo.environment["MIGRATION_CASE"] ?? ""
    private var windows: [NSWindow] = []
    private var events: [String] = []

    static func main() {
        let app = NSApplication.shared
        let delegate = MigrationApp()
        app.delegate = delegate
        app.setActivationPolicy(.regular)
        withExtendedLifetime(delegate) { app.run() }
    }

    private func makeWindow(_ view: NSView, title: String) -> NSWindow {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 420, height: 220),
            styleMask: .titled, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.title = title
        window.contentView = view
        window.center()
        windows.append(window)
        return window
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Use a menu command so the same editor can stay active through the update.
        let main = NSMenu()
        let application = NSMenuItem()
        main.addItem(application)
        application.submenu = NSMenu(title: "Migration")
        let item = NSMenuItem()
        main.addItem(item)
        let edit = NSMenu(title: "Edit")
        item.submenu = edit
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        edit.addItem(withTitle: "Update", action: #selector(update), keyEquivalent: "j").target = self
        NSApp.mainMenu = main

        let window: NSWindow
        if let fault = SaveFault(rawValue: scenario) {
            let left = Records()
            let right = Records()
            let owner = makeWindow(left, title: "Records")
            let other = makeWindow(right, title: "Neighbor")
            other.setFrameOrigin(NSPoint(x: owner.frame.maxX + 8, y: owner.frame.minY))
            other.orderFront(nil)
            // Instrument only the model and outgoing requests. Neither the
            // visible app nor its UI test calls the library's recorder.
            left.connect(to: right, fault: fault) {
                [weak self, weak owner, weak other, weak left, weak right] target, text, priority in
                guard let self, let owner, let other, let left, let right else { return }
                let destination = target === owner ? "left" : (target === other ? "right" : "unknown")
                let level = priority == .high ? "high" : (priority == .low ? "low" : "other")
                events.append("\(destination)-\(text)-\(level)")
                let models = [left.saved, right.saved].map { $0.joined(separator: ",") }
                owner.title = (["Records"] + models + [events.joined(separator: ",")]).joined(separator: "|")
            }
            window = owner
        } else if scenario == "touch" || scenario == "overlap" {
            window = makeWindow(LabelPair(overlap: scenario == "overlap"), title: "Labels")
        } else if scenario == "minimum" || scenario == "lower" {
            window = makeWindow(minimumPanel(tooSmall: scenario == "lower"), title: "Minimum")
            window.setContentSize(NSSize(width: 124, height: 150))
        } else {
            window = makeWindow(SearchPanel(), title: "Search")
        }
        window.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }

    @objc private func update() {
        guard let window = windows.first else { return }
        if let panel = window.contentView as? SearchPanel {
            if scenario == "resize" || scenario == "collapse" {
                panel.collapseOnResize = scenario == "collapse"
                window.setContentSize(NSSize(width: 320, height: 120))
            } else {
                DispatchQueue.main.async { [self] in
                    panel.complete(replace: scenario == "replace")
                    window.title = "Complete"
                }
                return
            }
        } else {
            window.setContentSize(NSSize(width: 123, height: 150))
        }
        window.layoutIfNeeded()
        window.title = "Complete"
    }
}
