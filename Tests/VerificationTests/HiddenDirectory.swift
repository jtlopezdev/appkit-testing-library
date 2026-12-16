import AppKit
import AppKitTesting

extension HiddenDriver {
    func exerciseDirectory(_ fault: Fault, monitor: DesktopMonitor) async throws -> Run {
        let host = try monitor.mount(DirectoryPane(fault: fault), size: DirectoryPane.size)
        defer { host.close() }
        var run = Run(fault: fault)
        let search = host.byRole(.textField, name: "Find contact", subrole: .searchField)
        let contacts = host.byRole(.table, name: "Contacts")
        let preview = host.byRole(.button, name: "Preview contact")
        let open = host.byRole(.button, name: "Open contact")
        let completed = host.byRole(.staticText, identifier: "completed")
        func label(_ id: String) throws -> String? {
            try host.byRole(.staticText, identifier: id).read().value
        }
        func selection(_ state: TableSnapshot) throws -> String {
            guard state.axRowCount == state.nativeRowCount,
                state.axSelectedRowIndexes == state.nativeSelectedRowIndexes
            else { throw Discrepancy("Inconsistent contact table or selection in \(fault).") }
            let rows = state.axSelectedRowIndexes
            return rows.isEmpty ? "none" : rows.map(String.init).joined(separator: ",")
        }
        func observe(_ step: String) throws {
            let state = try contacts.exactlyOne().tableSnapshot()
            guard state.visibleRows.map(\.index) == Array(0..<state.nativeRowCount),
                state.visibleRows.allSatisfy({ $0.isFullyVisible && $0.staticTexts.count == 2 })
            else {
                let mounted = state.visibleRows.map {
                    "\($0.index): \($0.staticTexts) full=\($0.isFullyVisible)"
                }
                throw Discrepancy(
                    "Expected \(state.nativeRowCount) complete rows at \(step) in \(fault), saw \(mounted).")
            }
            let names = state.visibleRows.map { $0.staticTexts.joined(separator: " | ") }
            run.record(step + ".query", try search.read().value)
            run.record(step + ".rows", String(state.axRowCount))
            run.record(step + ".names", names.joined(separator: ", "))
            run.record(step + ".selection", try selection(state))
            run.record(step + ".status", try label("status"))
            try monitor.check()
        }

        run.record("directory.ready", try label("opened"))
        run.record("search.count", String(try search.all().count))
        run.record("contacts.count", String(try contacts.all().count))
        run.record("preview.count", String(try preview.all().count))
        run.record("open.count", String(try open.all().count))
        let input = try search.exactlyOne()
        guard try input.geometry().centerHit != .missed else {
            throw Discrepancy("Search field center missed the control hierarchy.")
        }
        try input.focusForEditing()
        try host.typePrintableASCII("a")
        try observe("pending")
        run.record("pending.requests", try label("requests"))
        run.record("pending.delivery", try label("delivery"))
        try host.typePrintableASCII("l")
        // Only wait for completion. Query, ordering, row data and selection
        // are observations, never conditions for polling or retrying an action.
        _ = try await completed.wait(for: .value("1"))
        try observe("latest")
        run.record("latest.requests", try label("requests"))
        run.record("latest.delivery", try label("delivery"))
        try contacts.exactlyOne().requestFirstResponder()
        try host.pressKey(.downArrow)
        guard try contacts.exactlyOne().hasFocusNow() else {
            throw Discrepancy("Contacts lost focus in \(fault).")
        }
        try observe("chosen")
        run.record("chosen.preview", try label("preview"))
        try preview.exactlyOne().press(requiringCenterHit: true)
        _ = try await completed.wait(for: .value("2"))
        try observe("late")
        run.record("late.requests", try label("requests"))
        run.record("late.delivery", try label("delivery"))
        run.record("late.preview", try label("preview"))
        run.record("late.outcome", try label("opened"))
        try open.exactlyOne().press(requiringCenterHit: true)
        run.record("contact.open", try label("opened"))
        run.record("open.selection", try selection(contacts.exactlyOne().tableSnapshot()))
        run.mouseDowns = try label("pointer")
        try host.checkIsolation()
        try monitor.check()
        return run
    }
}
