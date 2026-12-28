import AppKitTesting

extension HiddenDriver {
    func exerciseShortcuts(_ fault: Fault, monitor: DesktopMonitor, throughWindow: Bool = false) throws -> Run
    {
        let host = try monitor.mount(ShortcutPane(fault: fault), size: ShortcutPane.size)
        defer { host.close() }
        func status(_ id: String) throws -> String? {
            try host.byRole(.staticText, identifier: id).read().value
        }
        func observedKey(_ id: String, accepted: Bool) throws -> String? {
            let event = try status(id + "Event")
            guard (event != "None") == accepted else {
                throw Discrepancy("The return value and observed \(id) key event disagree.")
            }
            try monitor.check()
            return event
        }
        let title = host.byRole(.textField, name: "Draft title")
        let review = host.byRole(.button, name: "Review")
        let save = host.byRole(.button, name: "Save")
        let copy = host.byRole(.button, name: "Save a copy")
        let dismiss = host.byRole(.button, name: "Dismiss")
        var run = Run(fault: fault)
        run.record("shortcuts.title", try title.read().value)
        run.record("review.count", String(try review.all().count))
        run.record("save.count", String(try save.all().count))
        run.record("copy.count", String(try copy.all().count))
        run.record("dismiss.count", String(try dismiss.all().count))
        try title.exactlyOne().focus(requiringCenterHit: true)
        try host.typePrintableASCII("memo")
        run.record("typed.title", try title.read().value)

        var route = [
            Check("typed.commit", try status("titleCommit")),
            Check("typed.action", try status("titleAtAction")),
        ]
        run.record("review.before", try status("review"))
        let reviewed = try review.exactlyOne().performKeyEquivalent(.return)
        run.record("review.event", try observedKey("review", accepted: reviewed))
        run.record("review.effect", try status("review"))
        run.record("review.title", try title.read().value)
        route.append(Check("review.commit", try status("titleCommit")))
        route.append(Check("review.input", try status("titleAtAction")))
        run.record("save.before", try status("save"))
        let saved = try save.exactlyOne().performKeyEquivalent(command: "s")
        run.record("save.event", try observedKey("save", accepted: saved))
        run.record("save.effect", try status("save"))
        run.record("save.title", try title.read().value)
        run.record("copy.before", try status("copy"))
        let copied = try copy.exactlyOne().performKeyEquivalent(command: "S")
        run.record("copy.event", try observedKey("copy", accepted: copied))
        run.record("copy.effect", try status("copy"))
        run.record("copy.original", try status("save"))
        run.record("escape.before", try status("dismiss"))
        let dismissed = try dismiss.exactlyOne().performKeyEquivalent(.escape)
        run.record("escape.event", try observedKey("dismiss", accepted: dismissed))
        run.record("escape.effect", try status("dismiss"))
        run.record("escape.title", try title.read().value)
        route.append(Check("escape.input", try status("titleAtAction")))
        run.record("flag.before", try status("flag"))
        let flag = try host.byRole(.button, name: "Flag").exactlyOne()
        let flagged = try flag.performKeyEquivalent(command: "!")
        run.record("flag.event", try observedKey("flag", accepted: flagged))
        run.record("flag.effect", try status("flag"))
        run.record("windows.shortcuts", try status("inputWindows"))
        run.record("click.before", try status("save"))
        try save.exactlyOne().press(requiringCenterHit: true)
        run.record("click.effect", try status("save"))
        run.record("click.title", try title.read().value)
        route.append(Check("click.commit", try status("titleCommit")))
        run.shortcutRoute = route
        run.mouseDowns = try status("pointer")
        if fault == .shortcutsHealthy {
            let link = try host.byRole(.button, name: "Link").exactlyOne()
            let handled =
                try throughWindow
                ? link.performWindowKeyEquivalent(command: "k") : link.performKeyEquivalent(command: "k")
            guard handled else {
                throw Discrepancy("Command-K was declined.")
            }
            run.linkRoute = try status("linkRoute")
        }
        try host.checkIsolation()
        try monitor.check()
        return run
    }
}
