import AppKit
import AppKitTesting

extension HiddenDriver {
    func exerciseTransfer(_ fault: Fault, monitor: DesktopMonitor) throws -> Run {
        let host = try monitor.mount(TransferPane(fault: fault), size: TransferPane.size)
        defer { host.close() }
        var run = Run(fault: fault)
        let documents = host.byRole(.table, name: "Documents")
        let folders = host.byRole(.outline, name: "Folders")
        let queue = host.byRole(.button, name: "Queue transfer")
        func text(_ id: String) throws -> String? {
            try host.byRole(.staticText, identifier: id).read().value
        }
        func read(_ list: Locator, focused: Bool = false) throws -> TableSnapshot {
            let handle = try list.exactlyOne()
            let state = try handle.tableSnapshot()
            guard try !focused || handle.hasFocusNow(),
                state.axRowCount == state.nativeRowCount,
                state.axSelectedRowIndexes == state.nativeSelectedRowIndexes
            else { throw Discrepancy("Lost focus or inconsistent selection in \(fault).") }
            try monitor.check()
            return state
        }
        func selection(_ state: TableSnapshot) -> String {
            state.axSelectedRowIndexes.map(String.init).joined(separator: ",")
        }
        func observe(_ step: String) throws {
            let state = try read(documents, focused: true)
            let names = try state.axSelectedRowIndexes.map { index in
                guard let row = state.visibleRows.first(where: { $0.index == index }),
                    row.isFullyVisible, row.staticTexts.count == 1, let name = row.staticTexts.first
                else { throw Discrepancy("Missing or clipped selected row \(index) at \(step) in \(fault).") }
                return name
            }
            run.record(step + ".selection", selection(state))
            run.record(step + ".names", names.joined(separator: ", "))
            run.record(step + ".feedback", try text("selectionCount"))
        }
        func destination(_ step: String) throws {
            let state = try read(folders, focused: true)
            guard state.visibleRows.map(\.index) == Array(0..<state.nativeRowCount),
                state.visibleRows.allSatisfy({ $0.isFullyVisible && $0.staticTexts.count == 1 })
            else { throw Discrepancy("The folder list is incomplete at \(step) in \(fault).") }
            run.record("folders." + step, state.visibleRows.flatMap(\.staticTexts).joined(separator: ", "))
            run.record("folders." + step + "Selection", selection(state))
            run.record("folders." + step + "Path", try text("path"))
        }

        run.record("transfer.ready", try text("result"))
        run.record("documents.count", String(try documents.all().count))
        run.record("folders.count", String(try folders.all().count))
        run.record("queue.count", String(try queue.all().count))
        run.record("documents.rows", String(try read(documents).axRowCount))
        try documents.exactlyOne().requestFirstResponder()
        try observe("initial")
        for index in 1...7 {
            try host.pressKey(.downArrow)
            try observe("down\(index)")
        }
        try host.pressKey(.downArrow, modifiers: .shift)
        try observe("extend")
        try host.pressKey(.downArrow, modifiers: .shift)
        try observe("extendAgain")
        try host.pressKey(.upArrow, modifiers: .shift)
        try observe("contract")
        try folders.exactlyOne().requestFirstResponder()
        try destination("initial")
        try host.pressKey(.rightArrow)
        try destination("expanded")
        try host.pressKey(.downArrow)
        try destination("chosen")
        run.record("documents.beforeQueue", selection(try read(documents)))
        run.record("queue.before", try text("result"))
        try queue.exactlyOne().press(requiringCenterHit: true)
        run.record("queue.outcome", try text("result"))
        run.record("documents.afterQueue", selection(try read(documents)))
        run.mouseDowns = try text("pointer")
        try host.checkIsolation()
        try monitor.check()
        return run
    }
}
