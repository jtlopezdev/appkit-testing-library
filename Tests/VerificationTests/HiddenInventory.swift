import AppKit
import AppKitTesting

extension HiddenDriver {
    func exerciseInventory(_ fault: Fault, monitor: DesktopMonitor) throws -> Run {
        let host = try monitor.mount(InventoryPane(fault: fault), size: InventoryPane.size)
        defer { host.close() }
        host.arrowKeyFlags = .functionOnly
        let table = host.byRole(.table, name: "Parts")
        let button = host.byRole(.button, name: "Ship parts")
        func status(_ id: String) throws -> String? {
            try host.byRole(.staticText, identifier: id).read().value
        }
        var run = Run(fault: fault)
        func observe(_ step: String, viewport: Bool = false) throws {
            let control = try table.exactlyOne()
            let state = try control.tableSnapshot()
            guard state.nativeRowCount == state.axRowCount,
                state.nativeSelectedRowIndexes == state.axSelectedRowIndexes,
                step == "after" || control.atLookup.isFocused
            else { throw Discrepancy("\(fault) inconsistent row count, selection or focus at \(step).") }
            let full = state.visibleRows.filter(\.isFullyVisible)
            guard full.allSatisfy({ $0.staticTexts.count == 3 }) else {
                throw Discrepancy("\(fault) missing data in mounted cells at \(step).")
            }
            let selected = state.axSelectedRowIndexes
            let shown = full.filter { selected.contains($0.index) }.map {
                $0.staticTexts.joined(separator: " ")
            }
            run.record(step + ".rows", String(state.axRowCount))
            run.record(step + ".selection", selected.map(String.init).joined(separator: ","))
            run.record(step + ".visibleSelection", shown.isEmpty ? "none" : shown.joined(separator: " | "))
            run.record(step + ".badge", try status("badge"))
            if viewport {
                run.record(step + ".viewport", full.map { $0.staticTexts[0] }.joined(separator: " "))
            }
            try monitor.check()
        }
        run.record("inventory.count", String(try table.all().count))
        run.record("ship.count", String(try button.all().count))
        run.record("ship.before", try status("receipt"))
        try table.exactlyOne().requestFirstResponder()
        try observe("start", viewport: true)
        try host.pressKey(.end)
        try observe("end", viewport: true)
        try host.pressKey(.home)
        try observe("home", viewport: true)
        try host.typePrintableASCII("z")
        try observe("typed")
        try host.pressKey(.downArrow, modifiers: .shift)
        try observe("range")
        try host.pressKey(.downArrow, modifiers: .shift)
        try observe("extended")
        try host.pressKey(.upArrow, modifiers: .shift)
        try observe("contracted")
        try button.exactlyOne().press(requiringCenterHit: true)
        run.record("ship.receipt", try status("receipt"))
        try observe("after")
        run.mouseDowns = try status("pointer")
        try host.checkIsolation()
        try monitor.check()
        return run
    }
}
