import AppKit
import AppKitTesting

extension FrameButton: LocalMouseEventTarget {}

extension HiddenDriver {
    func exerciseGallery(_ fault: Fault, monitor: DesktopMonitor) throws -> Run {
        _ = NSApplication.shared
        let window = PointerWindow(
            contentRect: NSRect(origin: .zero, size: GalleryPane.size), styleMask: [.titled, .closable],
            backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        window.contentViewController = GalleryPane(fault: fault)
        window.setContentSize(GalleryPane.size)
        let host = try monitor.mount(window: window)
        defer { host.close() }
        var run = Run(fault: fault)
        let a = host.byRole(.button, name: "Frame A")
        let b = host.byRole(.button, name: "Frame B")
        let c = host.byRole(.button, name: "Frame C")
        let d = host.byRole(.button, name: "Frame D")
        func text(_ id: String) throws -> String? {
            try host.byRole(.staticText, identifier: id).read().value
        }
        func observe(_ step: String) throws {
            for id in ["selection", "preview", "open", "comparison", "events", "counts"] {
                run.record(step + "." + id, try text(id))
            }
            try monitor.check()
        }
        run.record("a.count", String(try a.all().count))
        run.record("b.count", String(try b.all().count))
        run.record("c.count", String(try c.all().count))
        run.record("d.count", String(try d.all().count))
        try observe("initial")
        try a.exactlyOne().sendMouse(.click)
        try observe("single")
        try c.exactlyOne().sendMouse(.click, modifiers: .shift)
        try observe("range")
        try b.exactlyOne().sendMouse(.click, modifiers: .command)
        try observe("toggle")
        try d.exactlyOne().sendMouse(.click, modifiers: .option)
        try observe("option")
        try c.exactlyOne().sendMouse(.doubleClick)
        try observe("double")
        try b.exactlyOne().sendMouse(.doubleClick, modifiers: [.option, .shift])
        try observe("compare")
        run.windowMouseDowns = try text("windowDowns")
        run.record("windows.mouse", try text("inputWindows"))
        try host.checkIsolation()
        try monitor.check()
        return run
    }
}
