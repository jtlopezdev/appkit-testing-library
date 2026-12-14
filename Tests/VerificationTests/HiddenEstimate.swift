import AppKitTesting

extension HiddenDriver {
    func exerciseEstimate(_ fault: Fault, monitor: DesktopMonitor) throws -> Run {
        let host = try monitor.mount(EstimatePane(fault: fault), size: EstimatePane.size)
        defer { host.close() }
        var run = Run(fault: fault)
        let base = host.byRole(.textField, name: "Base")
        let fee = host.byRole(.textField, name: "Fee")
        func status(_ id: String) throws -> String? {
            try host.getByRole(.staticText, identifier: id).value
        }
        func observe(_ id: String, _ field: Element) throws {
            let range = try field.textSelection().range
            let text = "\(range.location)+\(range.length)"
            let readout = try status("position")
            guard field.isFocused, readout == text else {
                throw Discrepancy(
                    "\(fault) at \(id), AX reported \(text), readout \(readout.debugDescription).")
            }
            run.record(id, text)
            try monitor.check()
        }
        run.record("base.count", String(try base.all().count))
        run.record("fee.count", String(try fee.all().count))
        run.record("base.initial", try base.get().value)
        run.record("fee.initial", try fee.get().value)
        run.record("initial.cents", try status("amounts"))
        run.record("initial.total", try status("total"))
        try base.get().placeCaretAtCenter()
        try observe("base.caret", base.get())
        try base.get().selectAllText()
        try observe("base.selection", base.get())
        let steps = ["first", "second", "third", "whole", "point", "tenths", "complete"]
        for (step, key) in zip(steps, "2500.90") {
            try host.typeText(String(key))
            run.record("base.\(step).text", try base.get().value)
            try observe("base.\(step).position", base.get())
            run.record("base.\(step).cents", try status("amounts"))
        }
        try host.pressKey(.tab)
        run.record("base.committed", try base.get().value)
        run.record("tab.cents", try status("amounts"))
        run.record("tab.total", try status("total"))
        try observe("fee.selection", fee.get())
        for (step, key) in zip(["first", "whole", "point", "tenths", "complete"], "12,75") {
            try host.typeText(String(key))
            run.record("fee.\(step).text", try fee.get().value)
            try observe("fee.\(step).position", fee.get())
            run.record("fee.\(step).cents", try status("amounts"))
        }
        try host.pressKey(.shiftTab)
        run.record("fee.committed", try fee.get().value)
        try observe("back.selection", base.get())
        run.record("back.cents", try status("amounts"))
        run.record("back.total", try status("total"))
        run.record("estimate.before", try status("receipt"))
        try host.getByRole(.button, name: "Create estimate").press(requiringCenterHit: true)
        run.record("estimate.receipt", try status("receipt"))
        run.mouseDowns = try status("pointer")
        try host.checkIsolation()
        try monitor.check()
        return run
    }
}
