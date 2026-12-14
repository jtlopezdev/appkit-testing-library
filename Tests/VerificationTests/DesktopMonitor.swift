import AppKit

/// Monitors this test process only. Another app legitimately moving the mouse,
/// changing the clipboard or gaining focus must not make a hidden test flaky.
@MainActor
final class DesktopMonitor: NSObject {
    let audit: AppearanceAudit?
    private var events: [String] = []

    private let center: NotificationCenter

    init(center: NotificationCenter = .default, audit: AppearanceAudit? = nil) {
        self.center = center
        self.audit = audit
        super.init()
        for name in [
            NSApplication.didBecomeActiveNotification, NSWindow.didBecomeKeyNotification,
            NSWindow.didBecomeMainNotification, NSWindow.didChangeOcclusionStateNotification,
        ] {
            center.addObserver(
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
        try audit?.check()
    }

    func stop() { center.removeObserver(self) }
}
