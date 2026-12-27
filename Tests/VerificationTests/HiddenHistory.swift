import AppKit
import AppKitTesting

extension HiddenDriver {
    func exerciseInvalidation(monitor: DesktopMonitor) async throws -> SaveRepaint {
        var pending: [Bool] = []
        let run = try await history(.historyHealthy, .textKit1, monitor) { pending = $0 }
        return SaveRepaint(history: run, pending: pending)
    }

    func exerciseHistory(_ fault: Fault, monitor: DesktopMonitor) async throws -> Run {
        var main = try await history(fault, .textKit1, monitor)
        let modes: [HistoryMode] =
            fault == .historyHealthy ? [.textKit2, .omitRefresh1, .omitRefresh2] : [.textKit2]
        var probes: [HistorySample] = []
        for mode in modes {
            let extra = try await history(fault, mode, monitor)
            probes.append(HistorySample(mode, extra))
        }
        main.alternateHistories = probes
        return main
    }

    private func history(
        _ fault: Fault, _ mode: HistoryMode, _ monitor: DesktopMonitor,
        observeSave: (([Bool]) -> Void)? = nil
    ) async throws -> Run {
        let controller = HistoryPane(fault: fault, mode: mode)
        _ = NSApplication.shared
        let window = PointerWindow(
            contentRect: NSRect(origin: .zero, size: HistoryPane.size), styleMask: [.titled, .closable],
            backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        window.contentViewController = controller
        window.setContentSize(HistoryPane.size)
        let host = try monitor.mount(window: window)
        defer { host.close() }
        host.arrowKeysIncludeNumericPad = false
        var run = Run(fault: fault)
        let caption = host.byRole(.textArea, name: "Caption")
        func text(_ id: String) throws -> String? {
            try host.byRole(.staticText, identifier: id).read().value
        }
        func observe(_ step: String) throws {
            let field = try caption.exactlyOne()
            let selection = try field.textSelection.range
            let actual = "\(selection.location)+\(selection.length)"
            guard field.atLookup.isFocused, try text("position") == actual else {
                throw Discrepancy("\(fault) lost its editor or selection at \(step).")
            }
            run.record(step + ".text", field.atLookup.value)
            run.record(step + ".selection", actual)
            run.record(step + ".preview", try text("preview"))
            run.record(step + ".history", try text("history"))
            try monitor.check()
        }
        func press(_ name: String) throws {
            try host.byRole(.button, name: name).exactlyOne().press(requiringCenterHit: true)
        }
        run.record("caption.count", String(try caption.all().count))
        run.record("caption.initial", try caption.read().value)
        run.record("history.before", try text("receipt"))
        try caption.exactlyOne().focus(requiringCenterHit: true)
        try host.typePrintableASCII("cat")
        try await host.waitUntil("the typing group closes") { controller.finishedGrouping }
        try observe("typed")
        try host.pressKey(.leftArrow, modifiers: .shift)
        try observe("selected")
        try host.typePrintableASCII("r")
        try await host.waitUntil("the correction group closes") { controller.finishedGrouping }
        try observe("corrected")
        try press("Undo")
        try observe("undo")
        var route = [try Check("undo", text("route"))]
        try press("Redo")
        try observe("redo")
        route.append(try Check("redo", text("route")))
        try press("Undo")
        try observe("again")
        try host.pressKey(.rightArrow, modifiers: .command)
        try host.typePrintableASCII("!")
        try await host.waitUntil("the next edit closes") { controller.finishedGrouping }
        try observe("branch")
        try press("Redo")
        try observe("discarded")
        func repaint() throws -> String {
            let fills = try ["Current", "Delayed"].map { name in
                let item = try host.byRole(.image, name: name).exactlyOne()
                let frame = try item.geometry.frame
                guard let root = window.contentView, !frame.isEmpty, root.bounds.contains(frame),
                    let bitmap = root.bitmapImageRepForCachingDisplay(in: frame)
                else { throw Discrepancy("Missing save indicator.") }
                root.cacheDisplay(in: frame, to: bitmap)
                guard try item.geometry.frame == frame, window.contentView === root else {
                    throw Discrepancy("Save indicator moved during drawing.")
                }
                return try ArchiveDrawing.classify(bitmap)
            }
            return fills.joined(separator: " ")
        }
        let before = try fault == .historyHealthy ? repaint() : nil
        if let observeSave {
            let indicators = try ["Current", "Delayed"].map {
                try host.byRole(.image, name: $0).exactlyOne()
            }
            let pending = try host.observeLayerInvalidation(of: indicators) { try press("Save caption") }
            observeSave(pending)
        } else {
            try press("Save caption")
        }
        run.record("history.receipt", try text("receipt"))
        run.mouseDowns = try text("pointer")
        route.append(try Check("all", text("route")))
        route.append(try Check("downs", text("downs")))
        route.append(try Check("editor", text("engine")))
        if fault == .historyHealthy {
            route.append(Check("before.repaint", before))
            route.append(try Check("saved.repaint", repaint()))
            route.append(try Check("initial", text("version")))
            for tile in ["Original", "Backup"] {
                try host.byRole(.button, name: tile).exactlyOne().performAccessibilityPress()
                route.append(try Check(tile.lowercased(), text("version")))
                route.append(try Check(tile.lowercased() + ".downs", text("downs")))
            }
        }
        run.historyRoute = route
        try host.checkIsolation()
        try monitor.check()
        return run
    }
}
