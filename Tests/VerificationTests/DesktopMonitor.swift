import AppKit

/// Monitors this test process only. Another app legitimately moving the mouse,
/// changing the clipboard or gaining focus must not make a hidden test flaky.
@MainActor
final class DesktopMonitor: NSObject {
    private var events: [String] = []

    override init() {
        super.init()
        for name in [
            NSApplication.didBecomeActiveNotification, NSWindow.didBecomeKeyNotification,
            NSWindow.didBecomeMainNotification, NSWindow.didChangeOcclusionStateNotification,
        ] {
            NotificationCenter.default.addObserver(
                self, selector: #selector(received), name: name, object: nil)
        }
    }

    @objc private func received(_ note: Notification) {
        if note.name == NSWindow.didChangeOcclusionStateNotification,
            (note.object as? NSWindow)?.isVisible != true
        {
            return
        }
        events.append(note.name.rawValue)
    }

    func check() throws {
        if let app = NSApp,
            app.isActive || app.keyWindow != nil || app.mainWindow != nil
                || app.windows.contains(where: \.isVisible)
        {
            throw Discrepancy("The test process became active or presented a window.")
        }
        guard events.isEmpty else { throw Discrepancy("Desktop side effects detected \(events)") }
    }

    func stop() { NotificationCenter.default.removeObserver(self) }
}
