import AppKit
import AppKitTesting

extension ArchiveButton: LocalMouseEventTarget {}

extension HiddenDriver {
    func exerciseArchive(
        _ fault: Fault, monitor: DesktopMonitor, drawing: ArchiveDrawing? = nil
    ) throws -> Run {
        _ = NSApplication.shared
        let window = PointerWindow(
            contentRect: NSRect(origin: .zero, size: ArchivePane.size), styleMask: [.titled, .closable],
            backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        window.contentViewController = ArchivePane(fault: fault)
        window.setContentSize(ArchivePane.size)
        let host = try monitor.mount(window: window)
        defer { host.close() }
        var run = Run(fault: fault)
        let archive = host.byRole(.button, name: "Archive invoice")
        let undo = host.byRole(.button, name: "Undo archive")
        func text(_ id: String) throws -> String? {
            try host.byRole(.staticText, identifier: id).read().value
        }
        func unnamedButtons() throws -> String {
            do {
                try host.requireAccessibleNames(for: .button)
                return ""
            } catch let error as AppKitTestError where error.reason == .unlabeled {
                guard !error.candidates.isEmpty else { throw error }
                return try error.candidates.map { candidate in
                    guard let id = candidate.snapshot.identifier, !id.isEmpty else { throw error }
                    return id
                }.sorted().joined(separator: ",")
            }
        }
        func observe(_ step: String) throws {
            run.record(step + ".status", try text("status"))
            run.record(step + ".phase", try text("phase"))
            run.record(step + ".state", try text("highlight"))
            run.record(step + ".route", try text("delivery"))
            run.record(step + ".undo", try text("undoRoute"))
            try drawing?.observe(step, fault: fault, in: host, window: window)
            try monitor.check()
        }

        run.record("archive.ready", try text("record"))
        run.record("archive.count", String(try archive.all().count))
        run.record("undo.count", String(try undo.all().count))
        run.record("names.initial", try unnamedButtons())
        try observe("initial")
        let other = try undo.exactlyOne().geometry.frame
        try archive.exactlyOne().sendMouse(.drag(through: [NSPoint(x: other.midX, y: other.midY)]))
        try observe("outside")
        try archive.exactlyOne().sendMouse(.click)
        try observe("click")
        let frame = try archive.exactlyOne().geometry.frame
        try archive.exactlyOne().sendMouse(
            .drag(through: [
                NSPoint(x: frame.midX + frame.width / 4, y: frame.midY)
            ]))
        try observe("inside")
        run.record("archive.finalCount", String(try archive.all().count))
        let identified = host.byRole(.button, identifier: "archiveAction")
        run.record("archive.identifierCount", String(try identified.all().count))
        run.record("names.after", try unnamedButtons())
        run.windowMouseDowns = try text("windowDowns")
        // Keep this deliberately divergent window probe outside the paired trace.
        if fault == .archiveHealthy {
            try undo.exactlyOne().sendMouse(.click)
            run.undo = try UndoProbe(route: text("undoRoute"), result: text("status"))
        }
        try host.checkIsolation()
        try monitor.check()
        return run
    }
}
