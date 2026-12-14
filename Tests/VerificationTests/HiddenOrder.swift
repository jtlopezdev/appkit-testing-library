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
            try host.getByRole(.staticText, identifier: id).value
        }
        var run = Run(fault: fault)
        run.record("order.ready", try status("result"))
        run.record("quantity.count", String(try quantity.all().count))
        run.record("reference.count", String(try reference.all().count))
        run.record("confirm.count", String(try confirm.all().count))
        run.record("initial.quantity", try quantity.get().value)
        run.record("initial.reference", try reference.get().value)
        run.record("initial.note", try note.get().value)
        run.record("initial.validation", try status("validation"))
        run.record("initial.commit", try status("commit"))
        run.record("initial.review", try status("review"))
        try quantity.get().focus(requiringCenterHit: true)
        try host.typeText("0")
        run.record("zero.quantity", try quantity.get().value)
        run.record("zero.edits", try status("edits"))
        run.record("zero.commit", try status("commit"))
        try host.pressKey(.tab)
        run.record("rejected.quantity", try quantity.get().value)
        run.record("rejected.validation", try status("validation"))
        run.record("rejected.commit", try status("commit"))
        try monitor.check()
        // Never refocus after the attempted Tab. The next keystroke exposes
        // the real destination, including an incorrect early transfer.
        try host.pressKey(.delete)
        run.record("cleared.quantity", try quantity.get().value)
        run.record("cleared.reference", try reference.get().value)
        run.record("cleared.edits", try status("edits"))
        try host.typeText("12")
        run.record("corrected.quantity", try quantity.get().value)
        run.record("corrected.reference", try reference.get().value)
        run.record("corrected.edits", try status("edits"))
        run.record("corrected.commit", try status("commit"))
        try host.pressKey(.tab)
        run.record("tab.validation", try status("validation"))
        run.record("tab.commit", try status("commit"))
        run.record("tab.reference", try reference.get().value)
        try host.typeText("ok")
        run.record("typed.quantity", try quantity.get().value)
        run.record("typed.reference", try reference.get().value)
        run.record("typed.note", try note.get().value)
        run.record("typed.edits", try status("edits"))
        run.record("typed.review", try status("review"))
        try host.pressKey(.return)
        run.record("return.review", try status("review"))
        run.record("return.reference", try reference.get().value)
        run.record("return.result", try status("result"))
        try monitor.check()
        try confirm.get().press(requiringCenterHit: true)
        run.record("confirm.result", try status("result"))
        run.record("confirm.commit", try status("commit"))
        run.record("confirm.review", try status("review"))
        run.mouseDowns = try status("pointer")

        let suffix = host.byRole(.textField, name: "Suffix")
        run.record("append.before", try suffix.get().value)
        try suffix.get().focus(requiringCenterHit: true)
        try host.pressKey(.rightArrow)
        try host.typeText("x")
        run.record("append.after", try suffix.get().value)
        if fault == .orderHealthy {
            let before = try note.get()
            switch noteInput {
            case .focus:
                try before.focus(requiringCenterHit: true)
            case .centerCaret:
                try before.placeCaretAtCenter()
                guard try before.hasFocus(),
                    try before.textSelection().range == NSRange(location: 4, length: 0)
                else { throw Discrepancy("The caret missed the end of Note.") }
            }
            try host.typeText("x")
            run.prefilledField = [
                Check("before", before.value), Check("after", try note.get().value),
                Check("mouseDowns", try status("notePointer")),
            ]
        }
        try host.checkIsolation()
        try monitor.check()
        return run
    }
}
