import AppKitTesting
import Foundation

extension HiddenDriver {
    enum NoteInput { case focus, centerCaret }

    func exerciseOrder(_ fault: Fault, monitor: DesktopMonitor, noteInput: NoteInput = .focus) throws -> Run {
        let host = try monitor.mount(OrderPane(fault: fault), size: OrderPane.size)
        defer { host.close() }
        let quantity = host.byRole(.textField, name: "Quantity")
        let reference = host.byRole(.textField, name: "Reference")
        let note = host.byRole(.textField, name: "Note")
        let confirm = host.byRole(.button, name: "Confirm")
        func status(_ id: String) throws -> String? {
            try host.byRole(.staticText, identifier: id).read().value
        }
        var run = Run(fault: fault)
        run.record("order.ready", try status("result"))
        run.record("quantity.count", String(try quantity.all().count))
        run.record("reference.count", String(try reference.all().count))
        run.record("confirm.count", String(try confirm.all().count))
        run.record("initial.quantity", try quantity.read().value)
        run.record("initial.reference", try reference.read().value)
        run.record("initial.note", try note.read().value)
        run.record("initial.validation", try status("validation"))
        run.record("initial.commit", try status("commit"))
        run.record("initial.review", try status("review"))
        try quantity.exactlyOne().focusForEditing(requiringCenterHit: true)
        try host.typePrintableASCII("0")
        run.record("zero.quantity", try quantity.read().value)
        run.record("zero.edits", try status("edits"))
        run.record("zero.commit", try status("commit"))
        try host.pressKey(.tab)
        run.record("rejected.quantity", try quantity.read().value)
        run.record("rejected.validation", try status("validation"))
        run.record("rejected.commit", try status("commit"))
        try monitor.check()
        // Never refocus after the attempted Tab. The next keystroke exposes
        // the real destination, including an incorrect early transfer.
        try host.pressKey(.delete)
        run.record("cleared.quantity", try quantity.read().value)
        run.record("cleared.reference", try reference.read().value)
        run.record("cleared.edits", try status("edits"))
        try host.typePrintableASCII("12")
        run.record("corrected.quantity", try quantity.read().value)
        run.record("corrected.reference", try reference.read().value)
        run.record("corrected.edits", try status("edits"))
        run.record("corrected.commit", try status("commit"))
        try host.pressKey(.tab)
        run.record("tab.validation", try status("validation"))
        run.record("tab.commit", try status("commit"))
        run.record("tab.reference", try reference.read().value)
        try host.typePrintableASCII("ok")
        run.record("typed.quantity", try quantity.read().value)
        run.record("typed.reference", try reference.read().value)
        run.record("typed.note", try note.read().value)
        run.record("typed.edits", try status("edits"))
        run.record("typed.review", try status("review"))
        try host.pressKey(.return)
        run.record("return.review", try status("review"))
        run.record("return.reference", try reference.read().value)
        run.record("return.result", try status("result"))
        try monitor.check()
        try confirm.exactlyOne().press(requiringCenterHit: true)
        run.record("confirm.result", try status("result"))
        run.record("confirm.commit", try status("commit"))
        run.record("confirm.review", try status("review"))
        run.mouseDowns = try status("pointer")

        let suffix = host.byRole(.textField, name: "Suffix")
        run.record("append.before", try suffix.read().value)
        try suffix.exactlyOne().focusForEditing(requiringCenterHit: true)
        try host.pressKey(.rightArrow)
        try host.typePrintableASCII("x")
        run.record("append.after", try suffix.read().value)
        if fault == .orderHealthy {
            let before = try note.exactlyOne()
            switch noteInput {
            case .focus:
                try before.focusForEditing(requiringCenterHit: true)
            case .centerCaret:
                try before.placeCaretAtCenter()
                guard try before.hasFocusNow(),
                    try before.textSelection().range == NSRange(location: 4, length: 0)
                else { throw Discrepancy("The caret missed the end of Note.") }
            }
            try host.typePrintableASCII("x")
            run.prefilledField = [
                Check("before", before.atLookup.value), Check("after", try note.read().value),
                Check("mouseDowns", try status("notePointer")),
            ]
        }
        try host.checkIsolation()
        try monitor.check()
        return run
    }
}
