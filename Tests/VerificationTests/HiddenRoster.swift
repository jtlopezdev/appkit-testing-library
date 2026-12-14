import AppKit
import AppKitTesting

extension RosterCard: LocalMouseEventTarget {}

extension HiddenDriver {
    func exerciseRoster(_ fault: Fault, monitor: DesktopMonitor, steps: Int = 16) throws -> Run {
        _ = NSApplication.shared
        let window = PointerWindow(
            contentRect: NSRect(origin: .zero, size: RosterPane.size), styleMask: [.titled, .closable],
            backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        window.contentViewController = RosterPane(fault: fault)
        window.setContentSize(RosterPane.size)
        let host = try monitor.mount(window: window)
        defer { host.close() }

        var run = Run(fault: fault)
        func text(_ id: String) throws -> String? {
            try host.getByRole(.staticText, identifier: id).value
        }
        func observe(_ step: String) throws {
            run.record(step + ".roster", try text("members"))
            for key in ["status", "visits", "input", "counts"] {
                run.record(step + "." + key, try text(key))
            }
            try monitor.check()
        }
        func drag(_ name: String, to day: String, modifiers: NSEvent.ModifierFlags = []) throws {
            let target = try host.getByRole(.button, name: day).geometry()
            guard target.isCenterHittable else { throw Discrepancy("The center of \(day) is covered.") }
            let end = NSPoint(x: target.frame.midX, y: target.frame.midY)
            let source = try host.getByRole(.button, name: name)
            try source.sendLinearDrag(to: end, steps: steps, modifiers: modifiers)
            try host.checkIsolation()
        }
        for name in ["Ari", "Bo", "Tue", "Wed", "Thu"] {
            let count = try host.byRole(.button, name: name).all().count
            run.record(name.lowercased() + ".count", String(count))
        }
        let publish = host.byRole(.button, name: "Publish roster")
        run.record("publish.count", String(try publish.all().count))
        run.record("roster.before", try text("receipt"))
        try observe("initial")
        try drag("Ari", to: "Wed", modifiers: .option)
        try observe("add")
        try drag("Bo", to: "Thu")
        try observe("locked")
        try drag("Bo", to: "Tue")
        try observe("assign")
        try publish.get().press(requiringCenterHit: true)
        run.record("roster.receipt", try text("receipt"))
        run.record("roster.after", try text("members"))
        run.windowMouseDowns = try text("downs")
        run.mouseDowns = try text("pointer")
        try host.checkIsolation()
        try monitor.check()
        return run
    }
}
