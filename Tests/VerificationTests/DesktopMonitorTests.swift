import AppKit
import Testing

@MainActor
struct DesktopMonitorTests {
    @Test func anUnknownAppearanceCannotBeCountedAsARecordedRun() {
        #expect(throws: Discrepancy.self) { _ = try AppearanceAudit("unknown") }
    }

    @Test func aDifferentEffectiveAppearanceStopsTheAudit() throws {
        let audit = try AppearanceAudit("aqua")
        let window = NSWindow()
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let controller = NSViewController()
        controller.view = NSView()
        window.contentViewController = controller
        window.appearance = audit.appearance
        try audit.observe(window)
        controller.view.appearance = NSAppearance(named: .darkAqua)
        try #require(controller.view.effectiveAppearance.name != audit.appearance.name)
        #expect(throws: Discrepancy.self) { try audit.check() }
    }

    @Test func aClosedWindowCanLeaveItsControllerRetained() async throws {
        let audit = try AppearanceAudit("aqua")
        let monitor = DesktopMonitor(audit: audit)
        defer { monitor.stop() }
        let controller = NSViewController()
        controller.view = NSView()
        controller.view.appearance = audit.appearance
        let window = NSWindow()
        window.isReleasedWhenClosed = false
        window.appearance = audit.appearance
        window.contentViewController = controller
        let host = try monitor.mount(window: window)
        try host.checkIsolation()
        host.close()
        window.contentViewController = nil
        window.close()
        #expect(audit.count == 1)
        await #expect(throws: Discrepancy.self) { try await audit.requireReleased(timeout: .zero) }
        #expect(controller.view.window == nil)
    }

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
