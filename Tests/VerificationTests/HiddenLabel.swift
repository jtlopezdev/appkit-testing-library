import AppKit
import AppKitTesting

extension HiddenDriver {
    func exerciseLabel(_ fault: Fault, monitor: DesktopMonitor) throws -> Run {
        let window = PointerWindow(
            contentRect: NSRect(origin: .zero, size: LabelPane.size), styleMask: [.titled, .closable],
            backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        window.contentViewController = LabelPane(fault: fault)
        window.setContentSize(LabelPane.size)
        let host = try monitor.mount(window: window)
        defer { host.close() }
        var run = Run(fault: fault)
        func status(_ id: String) throws -> String? {
            try host.getByRole(.staticText, identifier: id).value
        }
        func position(_ id: String, in editor: Element) throws -> String {
            let range = try editor.textSelection().range
            let text = "\(range.location)+\(range.length)"
            let readout = try status("position")
            guard editor.isFocused, readout == text else {
                throw Discrepancy(
                    "\(fault) at \(id), AX reported \(text), readout \(readout.debugDescription).")
            }
            try monitor.check()
            return text
        }
        for (name, key) in [("Sender", "x"), ("Route", "x"), ("Unit", "2"), ("Code", "-")] {
            let field = host.byRole(.textField, name: name)
            let prefix = name.lowercased() + "."
            run.record(prefix + "count", String(try field.all().count))
            run.record(prefix + "initial", try field.get().value)
            try field.get().placeCaretAtCenterIfStable()
            run.record(prefix + "caret", try position(name, in: field.get()))
            try host.typeText(key)
            run.record(prefix + "edited", try field.get().value)
            run.record(prefix + "after", try position(name, in: field.get()))
            run.record(prefix + "changes", try status("edits"))
        }
        run.record("unit.preview", try status("preview"))
        let note = host.byRole(.textArea, name: "Note")
        run.record("note.count", String(try note.all().count))
        run.record("note.initial", try note.get().value)
        try note.get().placeCaretAtCenterIfStable()
        run.record("note.caret", try position("note", in: note.get()))
        try host.typeText("!")
        run.record("note.edited", try note.get().value)
        run.record("note.after", try position("note.after", in: note.get()))
        run.record("note.changes", try status("noteEdits"))
        var delivery: String
        do {
            try note.get().selectAllText()
            delivery = "selected"
        } catch let error as AppKitTestError where error.reason == .rejected {
            // The command may have left a partial selection. Measure it once.
            delivery = "rejected"
        }
        var route = [Check("delivery", delivery)]
        run.record("note.selection", try position("note.selection", in: note.get()))
        run.record("note.commands", try status("commands"))
        try host.typeText("ok")
        run.record("note.replaced", try note.get().value)
        run.record("note.end", try position("note.end", in: note.get()))
        run.record("note.total", try status("noteEdits"))
        run.record("label.before", try status("receipt"))
        try host.getByRole(.button, name: "Create label").press(requiringCenterHit: true)
        run.record("label.receipt", try status("receipt"))
        run.mouseDowns = try status("pointer")
        run.windowMouseDowns = try status("windowDowns")
        if fault == .labelHealthy {
            let sender = host.byRole(.textField, name: "Sender")
            try sender.get().placeCaretAtCenterIfStable()
            route.append(Check("sender.overrides", try status("overrides")))
            route.append(Check("sender.position", try position("sender", in: sender.get())))
            try host.typeText("q")
            route.append(Check("sender.insert", try sender.get().value))
            try sender.get().selectAllText()
            route.append(Check("sender.intercepts", try status("intercepts")))
            route.append(Check("sender.selection", try position("sender.all", in: sender.get())))
            try host.typeText("n")
            route.append(Check("sender.result", try sender.get().value))
        }
        run.labelRoute = route
        try host.checkIsolation()
        try monitor.check()
        return run
    }
}
