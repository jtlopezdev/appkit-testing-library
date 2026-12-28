import AppKit
import AppKitTesting

extension HiddenDriver {
    func requireSelectAllInterception(_ original: Element, count: () throws -> String?) throws {
        guard try count() == "0" else { throw Discrepancy("Unexpected prior interception.") }
        let handled = try original.performFocusedWindowKeyEquivalent(command: "a")
        let after = try count()
        guard handled, after == "1" else {
            throw Discrepancy("Select All requires window consumption and one interception.")
        }
    }

    func exerciseLabel(_ fault: Fault, monitor: DesktopMonitor, throughWindow: Bool = false) throws -> Run {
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
            try host.byRole(.staticText, identifier: id).read().value
        }
        func position(_ id: String, in editor: Element) throws -> String {
            let range = try editor.textSelection.range
            let text = "\(range.location)+\(range.length)"
            let readout = try status("position")
            guard editor.atLookup.isFocused, readout == text else {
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
            run.record(prefix + "initial", try field.read().value)
            try field.exactlyOne().placeCaretAtCenter(requiringStableIndex: true)
            run.record(prefix + "caret", try position(name, in: field.exactlyOne()))
            try host.typePrintableASCII(key)
            run.record(prefix + "edited", try field.read().value)
            run.record(prefix + "after", try position(name, in: field.exactlyOne()))
            run.record(prefix + "changes", try status("edits"))
        }
        run.record("unit.preview", try status("preview"))
        let note = host.byRole(.textArea, name: "Note")
        run.record("note.count", String(try note.all().count))
        run.record("note.initial", try note.read().value)
        try note.exactlyOne().placeCaretAtCenter(requiringStableIndex: true)
        run.record("note.caret", try position("note", in: note.exactlyOne()))
        try host.typePrintableASCII("!")
        run.record("note.edited", try note.read().value)
        run.record("note.after", try position("note.after", in: note.exactlyOne()))
        run.record("note.changes", try status("noteEdits"))
        var delivery: String
        do {
            try note.exactlyOne().selectAllText()
            delivery = "selected"
        } catch let error as AppKitTestError where error.reason == .rejected {
            // The command may have left a partial selection. Measure it once.
            delivery = "rejected"
        }
        var route = [Check("delivery", delivery)]
        run.record("note.selection", try position("note.selection", in: note.exactlyOne()))
        run.record("note.commands", try status("commands"))
        try host.typePrintableASCII("ok")
        run.record("note.replaced", try note.read().value)
        run.record("note.end", try position("note.end", in: note.exactlyOne()))
        run.record("note.total", try status("noteEdits"))
        run.record("label.before", try status("receipt"))
        try host.byRole(.button, name: "Create label").exactlyOne().press(requiringCenterHit: true)
        run.record("label.receipt", try status("receipt"))
        run.mouseDowns = try status("pointer")
        run.windowMouseDowns = try status("windowDowns")
        if fault == .labelHealthy {
            let sender = host.byRole(.textField, name: "Sender")
            let original = try sender.exactlyOne()
            if throughWindow {
                // Focus can give the same selection as the custom click.
                // Keep the mouse override count independent of the selection.
                try original.focus(requiringCenterHit: true)
            } else {
                try original.placeCaretAtCenter(requiringStableIndex: true)
            }
            route.append(Check("sender.overrides", try status("overrides")))
            route.append(Check("sender.position", try position("sender", in: sender.exactlyOne())))
            if throughWindow {
                try original.typePrintableASCII("q")
            } else {
                try host.typePrintableASCII("q")
            }
            route.append(Check("sender.insert", try sender.read().value))
            if throughWindow {
                try requireSelectAllInterception(original) { try status("intercepts") }
            } else {
                try sender.exactlyOne().selectAllText()
            }
            route.append(Check("sender.intercepts", try status("intercepts")))
            route.append(Check("sender.selection", try position("sender.all", in: sender.exactlyOne())))
            if throughWindow {
                try original.typePrintableASCII("n")
            } else {
                try host.typePrintableASCII("n")
            }
            route.append(Check("sender.result", try sender.read().value))
        }
        run.labelRoute = route
        try host.checkIsolation()
        try monitor.check()
        return run
    }
}
