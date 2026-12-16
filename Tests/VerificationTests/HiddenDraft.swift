import AppKit
import AppKitTesting

extension HiddenDriver {
    func exerciseDraft(_ fault: Fault, monitor: DesktopMonitor) throws -> Run {
        var run = try draft(fault, monitor: monitor, functionOnly: false)
        // Independent fixture. Do not replay an action in a live editor.
        let alternate = try draft(fault, monitor: monitor, functionOnly: true)
        guard run.checks == alternate.checks, run.mouseDowns == alternate.mouseDowns,
            run.menu == alternate.menu
        else {
            throw Discrepancy("Arrow metadata changed an editor observation in \(fault).")
        }
        run.functionOnlyDraftKeys = alternate.draftKeys
        return run
    }

    private func draft(_ fault: Fault, monitor: DesktopMonitor, functionOnly: Bool) throws -> Run {
        let host = try monitor.mount(DraftPane(fault: fault), size: DraftPane.size)
        defer { host.close() }
        if functionOnly { host.arrowKeyFlags = .functionOnly }
        var run = Run(fault: fault)
        let editor = host.byRole(.textArea, name: "Draft")
        let save = host.byRole(.button, name: "Save draft")
        func status(_ identifier: String) throws -> String? {
            try host.byRole(.staticText, identifier: identifier).read().value
        }
        func observe(_ step: String) throws {
            let current = try editor.exactlyOne()
            guard current.atLookup.isFocused else { throw Discrepancy("Lost focus at \(step).") }
            let selection = try current.textSelection()
            let range = selection.range
            let description = "\(range.location)+\(range.length) [\(selection.text)]"
            guard let display = try status("selection"), display.utf8.elementsEqual(description.utf8) else {
                throw Discrepancy("AX and the editor's selection readout disagree at \(step).")
            }
            run.record(step + ".text", current.atLookup.value)
            run.record(step + ".selection", description)
            run.record(step + ".edits", try status("edits"))
            try monitor.check()
        }

        run.record("draft.ready", try status("saved"))
        run.record("draft.count", String(try editor.all().count))
        run.record("save.count", String(try save.all().count))
        run.record("draft.initial", try editor.read().value)
        try editor.exactlyOne().focusForEditing(requiringCenterHit: true)
        try host.pressKey(.downArrow)
        try observe("end")
        try host.pressKey(.leftArrow)
        try observe("left")
        try host.pressKey(.leftArrow, modifiers: .shift)
        try observe("mark")
        try host.pressKey(.leftArrow, modifiers: .shift)
        try observe("pair")
        try host.typePrintableASCII("B")
        try observe("replace")
        try host.pressKey(.forwardDelete)
        try observe("delete")
        try host.typePrintableASCII(" cd")
        try observe("append")
        try host.pressKey(.leftArrow, modifiers: [.shift, .option])
        try observe("word")
        try host.typePrintableASCII("tag")
        try observe("tag")
        run.draftKeys = try status("keys")
        run.record("windows.editor", try status("inputWindows"))
        run.record("review.before", try status("review"))
        guard try host.performKeyEquivalent(.return, modifiers: .command) else {
            throw Discrepancy("The draft declined Command-Return.")
        }
        run.record("review.shortcut", try status("shortcut"))
        run.record("review.result", try status("review"))
        run.record("review.text", try editor.read().value)
        run.record("windows.review", try status("inputWindows"))
        if fault == .draftHealthy {
            let answer = try host.performKeyEquivalent(.return, modifiers: [.shift, .command])
            run.menu = MenuProbe(answer: answer, effect: try status("menuRoute"))
        }
        run.record("save.before", try status("saved"))
        try save.exactlyOne().press(requiringCenterHit: true)
        run.record("draft.saved", try status("saved"))
        run.record("draft.afterSave", try editor.read().value)
        run.mouseDowns = try status("pointer")
        if fault == .draftHealthy {
            run.record("windows.declined", try status("inputWindows"))
            host.arrowKeyFlags = .functionOnly
            try host.byRole(.textArea, name: "Key sample").exactlyOne().requestFirstResponder()
            let samples: [(String, AppKitTesting.Key, NSEvent.ModifierFlags)] = [
                ("tab", .tab, []), ("shiftTab", .shiftTab, []), ("delete", .delete, []),
                ("escape", .escape, []), ("return", .return, []), ("left", .leftArrow, []),
                ("right", .rightArrow, []), ("up", .upArrow, []), ("down", .downArrow, []),
                ("home", .home, []), ("end", .end, []), ("forwardDelete", .forwardDelete, []),
                ("optionDelete", .delete, .option), ("optionForwardDelete", .forwardDelete, .option),
                ("shiftReturn", .return, .shift), ("optionReturn", .return, .option),
                ("shiftHome", .home, .shift), ("shiftEnd", .end, .shift),
                ("extend", .rightArrow, [.shift, .option]), ("shiftDelete", .delete, .shift),
            ]
            for (id, key, flags) in samples {
                try host.pressKey(key, modifiers: flags)
                run.record("keys." + id, try status("keySample"))
                try monitor.check()
            }
            for byte in UInt8(32)...126 {
                try host.typePrintableASCII(String(Unicode.Scalar(byte)))
                run.record("ascii.\(byte)", try status("keySample"))
                try monitor.check()
            }
            run.record("windows.sample", try status("inputWindows"))
        }
        try host.checkIsolation()
        try monitor.check()
        return run
    }
}
