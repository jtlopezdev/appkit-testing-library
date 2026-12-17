import AppKitTesting

extension HiddenDriver {
    func exerciseEstimate(_ fault: Fault, monitor: DesktopMonitor) throws -> Run {
        let host = try monitor.mount(EstimatePane(fault: fault), size: EstimatePane.size)
        defer { host.close() }
        var run = Run(fault: fault)
        let base = host.byRole(.textField, name: "Base")
        let fee = host.byRole(.textField, name: "Fee")
        func status(_ id: String) throws -> String? {
            try host.byRole(.staticText, identifier: id).read().value
        }
        func observe(_ id: String, _ field: Element) throws {
            let range = try field.textSelection.range
            let text = "\(range.location)+\(range.length)"
            let readout = try status("position")
            guard field.atLookup.isFocused, readout == text else {
                throw Discrepancy(
                    "\(fault) at \(id), AX reported \(text), readout \(readout.debugDescription).")
            }
            run.record(id, text)
            try monitor.check()
        }
        run.record("base.count", String(try base.all().count))
        run.record("fee.count", String(try fee.all().count))
        run.record("base.initial", try base.read().value)
        run.record("fee.initial", try fee.read().value)
        run.record("initial.cents", try status("amounts"))
        run.record("initial.total", try status("total"))
        try base.exactlyOne().placeCaretAtCenter()
        try observe("base.caret", base.exactlyOne())
        try base.exactlyOne().selectAllText()
        try observe("base.selection", base.exactlyOne())
        let steps = ["first", "second", "third", "whole", "point", "tenths", "complete"]
        for (step, key) in zip(steps, "2500.90") {
            try host.typePrintableASCII(String(key))
            run.record("base.\(step).text", try base.read().value)
            try observe("base.\(step).position", base.exactlyOne())
            run.record("base.\(step).cents", try status("amounts"))
        }
        try host.pressKey(.tab)
        run.record("base.committed", try base.read().value)
        run.record("tab.cents", try status("amounts"))
        run.record("tab.total", try status("total"))
        try observe("fee.selection", fee.exactlyOne())
        for (step, key) in zip(["first", "whole", "point", "tenths", "complete"], "12,75") {
            try host.typePrintableASCII(String(key))
            run.record("fee.\(step).text", try fee.read().value)
            try observe("fee.\(step).position", fee.exactlyOne())
            run.record("fee.\(step).cents", try status("amounts"))
        }
        try host.pressKey(.tab, modifiers: .shift)
        run.record("fee.committed", try fee.read().value)
        try observe("back.selection", base.exactlyOne())
        run.record("back.cents", try status("amounts"))
        run.record("back.total", try status("total"))
        run.record("estimate.before", try status("receipt"))
        try host.byRole(.button, name: "Create estimate").exactlyOne().press(requiringCenterHit: true)
        run.record("estimate.receipt", try status("receipt"))
        run.mouseDowns = try status("pointer")
        try host.checkIsolation()
        try monitor.check()
        return run
    }
}
