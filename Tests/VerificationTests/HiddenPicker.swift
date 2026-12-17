import AppKit
import AppKitTesting

extension ActionView: LocalMouseEventTarget {}

extension HiddenDriver {
    func exercisePicker(_ fault: Fault, monitor: DesktopMonitor) throws -> Run {
        var run = try picker(fault, monitor: monitor, mouse: false)
        if run.boundarySelection != nil {
            // A separate controller preserves the original, unmodified AX
            // comparison. Repeat the entire healthy trace with local handlers.
            let probe = try picker(fault, monitor: monitor, mouse: true)
            run.pickerHandlers = PickerHandlerProbe(
                checks: probe.checks, openMouseDowns: probe.mouseDowns,
                clearMouseDowns: probe.boundaryMouseDowns, selection: probe.boundarySelection,
                opened: probe.boundaryOutcome)
        }
        return run
    }

    private func picker(_ fault: Fault, monitor: DesktopMonitor, mouse: Bool) throws -> Run {
        let host = try monitor.mount(SpacePicker(fault: fault), size: SpacePicker.size)
        defer { host.close() }
        try monitor.check()
        var run = Run(fault: fault)
        let field = host.byRole(.textField, name: "Filter spaces", subrole: .searchField)
        let results = host.byRole(.table, name: "Spaces")
        let actions = try host.byRole(.group, name: "Space actions").exactlyOne()
        let open = host.byRole(.button, name: "Open space", within: actions)
        func activate(_ element: Element) throws {
            if mouse {
                try element.sendMouse(.click)
            } else {
                try element.performAccessibilityPress()
            }
        }
        func outcome() throws -> String? {
            try host.byRole(.staticText, identifier: "opened").read().value
        }
        func snapshot() throws -> Element.TableSnapshot {
            let state = try results.exactlyOne().tableSnapshot
            guard state.axRowCount == state.nativeRowCount,
                state.axSelectedRowIndexes == state.nativeSelectedRowIndexes,
                state.visibleRows.map(\.index) == Array(0..<state.nativeRowCount)
            else {
                throw Discrepancy(
                    "\(fault) after \(run.checks.last?.key ?? "setup") has AX \(state.axRowCount) rows selected \(Array(state.axSelectedRowIndexes)), native \(state.nativeRowCount) selected \(Array(state.nativeSelectedRowIndexes)), mounted \(state.visibleRows.map(\.index))."
                )
            }
            return state
        }
        func selection(_ state: Element.TableSnapshot) -> String {
            let indexes = state.axSelectedRowIndexes
            return indexes.isEmpty ? "none" : indexes.map(String.init).joined(separator: ",")
        }
        func observe(_ step: String) throws {
            let state = try snapshot()
            guard state.visibleRows.allSatisfy({ $0.staticTexts.count == 2 }) else {
                throw Discrepancy("Expected two distinct cell labels for each space.")
            }
            let text = state.visibleRows.map { $0.staticTexts.joined(separator: " | ") }
            run.record(step + ".filter", try field.read().value)
            run.record(step + ".rows", String(state.axRowCount))
            run.record(step + ".selection", selection(state))
            run.record(step + ".text", text.joined(separator: ", "))
            run.record(step + ".status", try host.byRole(.staticText, identifier: "status").read().value)
            try monitor.check()
        }

        run.record("picker.ready", try outcome())
        run.record("search.count", String(try field.all().count))
        run.record("table.count", String(try results.all().count))
        run.record("actions.count", String(try host.byRole(.group, name: "Space actions").oneOrMore().count))
        run.record("open.globalCount", String(try host.byRole(.button, name: "Open space").oneOrMore().count))
        run.record("open.count", String(try open.all().count))
        try observe("initial")
        let input = try field.exactlyOne()
        // Search fields may hit an internal descendant. The hidden observation
        // checks keyboard focus, while the visible driver must actually click.
        guard try input.geometry.centerHit != .missed else {
            throw Discrepancy("Search field center missed the control hierarchy.")
        }
        try input.focus()
        try host.typePrintableASCII("xx")
        try observe("empty")
        run.record("empty.beforeReturn", try outcome())
        try host.pressKey(.return)
        run.record("empty.return", try outcome())
        try host.pressKey(.leftArrow, modifiers: .shift)
        try host.pressKey(.leftArrow, modifiers: .shift)
        try host.typePrintableASCII("a")
        try observe("edited")
        try host.pressKey(.downArrow)
        run.record("firstDown.selection", try selection(snapshot()))
        try host.pressKey(.downArrow)
        run.record("secondDown.selection", try selection(snapshot()))
        try host.typePrintableASCII("t")
        try observe("narrowed")
        run.record("narrowed.beforeReturn", try outcome())
        try host.pressKey(.return)
        run.record("return.outcome", try outcome())
        try host.pressKey(.upArrow)
        run.record("up.selection", try selection(snapshot()))
        run.record("up.outcome", try outcome())
        try activate(open.exactlyOne())
        run.record("press.outcome", try outcome())
        run.record("press.selection", try selection(snapshot()))
        run.mouseDowns = try host.byRole(.staticText, identifier: "pointer").read().value

        if let probe = try host.byRole(.button, name: "Clear selection", within: actions).atMostOne() {
            guard try host.byRole(.staticText, identifier: "clearPointer").read().value == "0" else {
                throw Discrepancy("Clear received an unexpected mouse event before its probe.")
            }
            try activate(probe)
            run.boundarySelection = try selection(snapshot())
            run.boundaryMouseDowns = try host.byRole(.staticText, identifier: "clearPointer").read().value
            run.boundaryOutcome = try outcome()
        }
        try monitor.check()
        return run
    }
}
