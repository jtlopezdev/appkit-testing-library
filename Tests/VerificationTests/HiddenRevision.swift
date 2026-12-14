import AppKit
import AppKitTesting

extension HiddenDriver {
    func exerciseRevision(_ fault: Fault, monitor: DesktopMonitor) throws -> Run {
        let host = try monitor.mount(RevisionPane(fault: fault), size: RevisionPane.size)
        defer { host.close() }
        host.arrowKeyFlags = .functionOnly
        let heading = host.byRole(.textField, name: "Heading")
        let find = host.byRole(.textField, name: "Find", subrole: .searchField)
        let body = host.byRole(.textArea, name: "Note")
        let publish = host.byRole(.button, name: "Publish")
        var run = Run(fault: fault)
        func status(_ id: String) throws -> String? {
            try host.getByRole(.staticText, identifier: id).value
        }
        func observe(_ id: String, _ editor: Element) throws {
            let range = try editor.textSelection().range
            let text = "\(range.location)+\(range.length)"
            guard editor.isFocused, try status("position") == text else {
                throw Discrepancy(
                    "Focus or selection readout disagrees with AX at \(id), AX reported \(text).")
            }
            run.record(id, text)
            try monitor.check()
        }
        run.record("heading.count", String(try heading.all().count))
        run.record("find.count", String(try find.all().count))
        run.record("doc.count", String(try body.all().count))
        run.record("publish.count", String(try publish.all().count))
        run.record("heading.initial", try heading.get().value)
        run.record("find.initial", try find.get().value)
        run.record("doc.initial", try body.get().value)
        try heading.get().focus(requiringCenterHit: true)
        let moves: [(String, AppKitTesting.Key, NSEvent.ModifierFlags)] = [
            ("left", .leftArrow, .command), ("first", .rightArrow, .shift),
            ("collapse", .upArrow, [.command, .shift]), ("end", .rightArrow, .command),
            ("full", .leftArrow, [.command, .shift]), ("down", .downArrow, .command),
            ("step", .leftArrow, []), ("tail", .downArrow, [.shift, .command]),
            ("back", .upArrow, [.command, .shift]),
        ]
        for (id, key, flags) in moves {
            try host.pressKey(key, modifiers: flags)
            try observe("heading." + id, heading.get())
        }
        let commands = try status("headingCommands")
        try host.typeText("Log")
        run.record("heading.after", try heading.get().value)
        try host.pressKey(.tab)
        try observe("find.tab", find.get())
        try host.pressKey(.downArrow, modifiers: .command)
        try observe("find.down", find.get())
        try host.typeText("e")
        run.record("find.query", try find.get().value)
        run.record("find.preview", try status("matches"))
        run.record("heading.unchanged", try heading.get().value)
        try body.get().focus(requiringCenterHit: true)
        let lines: [(String, AppKitTesting.Key, Bool)] = [
            ("end", .downArrow, false), ("line", .leftArrow, false), ("last", .rightArrow, true),
            ("start", .upArrow, false), ("all", .downArrow, true), ("right", .rightArrow, false),
            ("word", .leftArrow, true), ("reverse", .upArrow, true),
        ]
        for (id, key, extend) in lines {
            try host.pressKey(key, modifiers: extend ? [.command, .shift] : .command)
            try observe("doc." + id, body.get())
        }
        try host.typeText("Hi")
        run.record("doc.text", try body.get().value)
        try observe("doc.caret", body.get())
        run.record("doc.trace", try status("trace"))
        run.record("doc.edits", try status("edits"))
        run.record("heading.final", try heading.get().value)
        run.record("find.after", try status("matches"))
        run.record("publish.before", try status("published"))
        try publish.get().press(requiringCenterHit: true)
        run.record("revision.receipt", try status("published"))
        run.record("publish.after", try body.get().value)
        run.record("popups.before", try status("popups"))
        run.mouseDowns = try status("pointer")
        var route = [
            Check("other.offers", try status("otherOffers")),
            Check("focused.offers", try status("focusedOffers")),
            Check("heading.commands", commands),
        ]
        if fault == .revisionHealthy {
            try heading.get().focus(requiringCenterHit: true)
            try host.pressKey(.rightArrow)
            route.append(Check("heading.start", try status("position")))
            try host.pressKey(.leftArrow, modifiers: .command)
            route.append(Check("heading.moved", try status("position")))
            route.append(Check("heading.intercepts", try status("intercepts")))
            try host.typeText("!")
            route.append(Check("heading.edit", try heading.get().value))
        }
        run.revisionRoute = route
        try host.checkIsolation()
        try monitor.check()
        return run
    }
}
