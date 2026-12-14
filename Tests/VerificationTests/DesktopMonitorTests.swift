import AppKit
import Testing

@MainActor
struct DesktopMonitorTests {
    @Test func transientPresentationRemainsAFailureAfterCleanup() throws {
        for name in [
            NSApplication.didBecomeActiveNotification, NSWindow.didBecomeKeyNotification,
            NSWindow.didBecomeMainNotification,
        ] {
            let center = NotificationCenter()
            let monitor = DesktopMonitor(center: center)
            try monitor.check()
            center.post(name: name, object: nil)
            monitor.stop()
            #expect(throws: Discrepancy.self) { try monitor.check() }
        }
    }

    @Test func removingTheMonitorIsIdempotentAndStopsNewObservations() throws {
        let center = NotificationCenter()
        let monitor = DesktopMonitor(center: center)
        monitor.stop()
        monitor.stop()
        center.post(name: NSWindow.didBecomeKeyNotification, object: nil)
        try monitor.check()
    }
}
