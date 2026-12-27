import AppKit
import AppKitTesting
import Testing

extension ReferenceStudies.HiddenDriver {
    @Test func checksEveryScenarioWithoutPresentingAWindow() async throws {
        let environment = ProcessInfo.processInfo.environment
        let name = environment["APPKIT_TESTING_APPEARANCE"] ?? ""
        let audit = try name.isEmpty ? nil : AppearanceAudit(name)
        let drawingPath = environment["APPKIT_TESTING_DRAWING"] ?? ""
        let drawing = drawingPath.isEmpty ? nil : ArchiveDrawing()
        guard drawing == nil || audit != nil else {
            throw Discrepancy("Drawing comparison requires an audited appearance.")
        }
        let monitor = DesktopMonitor(audit: audit)
        defer { monitor.stop() }
        let original = NSApplication.shared.appearance
        if let audit { NSApp.appearance = audit.appearance }
        defer { if audit != nil { NSApp.appearance = original } }
        var runs: [Run] = []
        for fault in Fault.allCases {
            // Give queued AppKit work and other main-actor tests a turn
            // between fixtures. Keep each workflow's observation window intact.
            await Task.yield()
            try monitor.check()
            let before = audit?.count
            switch fault.workflow {
            case .archive: runs.append(try exerciseArchive(fault, monitor: monitor, drawing: drawing))
            case .draft: runs.append(try exerciseDraft(fault, monitor: monitor))
            case .transfer: runs.append(try exerciseTransfer(fault, monitor: monitor))
            case .schedule: runs.append(try exerciseSchedule(fault, monitor: monitor))
            case .order: runs.append(try exerciseOrder(fault, monitor: monitor))
            case .shortcuts: runs.append(try exerciseShortcuts(fault, monitor: monitor))
            case .directory: runs.append(try await exerciseDirectory(fault, monitor: monitor))
            case .gallery: runs.append(try exerciseGallery(fault, monitor: monitor))
            case .revision: runs.append(try exerciseRevision(fault, monitor: monitor))
            case .label: runs.append(try exerciseLabel(fault, monitor: monitor))
            case .estimate: runs.append(try exerciseEstimate(fault, monitor: monitor))
            case .history: runs.append(try await exerciseHistory(fault, monitor: monitor))
            case .roster: runs.append(try exerciseRoster(fault, monitor: monitor))
            case .inventory: runs.append(try exerciseInventory(fault, monitor: monitor))
            case .settings: runs.append(try await exerciseSettings(fault, monitor: monitor))
            case .form: runs.append(try exercise(fault, monitor: monitor))
            case .picker: runs.append(try exercisePicker(fault, monitor: monitor))
            }
            try monitor.check()
            if let audit, let before {
                // Draft also tries alternate arrow flags. The healthy picker
                // repeats the workflow on an independent mouse fixture.
                let expected =
                    switch fault.workflow {
                    case .history: fault == .historyHealthy ? 4 : 2
                    case .draft: 2
                    default: fault == .pickerHealthy ? 2 : 1
                    }
                guard audit.count - before == expected else {
                    throw Discrepancy("Missed a hosted fixture for \(fault).")
                }
            }
        }
        try validate(runs, lane: .hidden)

        // Each route starts over, preserving all direct-input negative controls.
        let beforeProbes = audit?.count
        let probes = try await AlternateInputs(
            order: exerciseOrder(.orderHealthy, monitor: monitor, noteInput: .centerCaret),
            shortcuts: exerciseShortcuts(.shortcutsHealthy, monitor: monitor, throughWindow: true),
            revision: exerciseRevision(.revisionHealthy, monitor: monitor, throughWindow: true),
            label: exerciseLabel(.labelHealthy, monitor: monitor, throughWindow: true),
            save: exerciseInvalidation(monitor: monitor))
        try probes.validate()
        if let audit, let beforeProbes, audit.count != beforeProbes + 5 {
            throw Discrepancy("Missing independent caret, shortcut or redraw fixture.")
        }
        try monitor.check()
        if let audit {
            try await audit.requireReleased()
            try monitor.check()
            print("MEASURE  \(audit.name) verified and released \(audit.count) hosted fixtures")
            if let drawing {
                let result = ArchiveDrawingResult(appearance: audit.name, samples: drawing.samples)
                try JSONEncoder().encode(result).write(
                    to: URL(fileURLWithPath: drawingPath), options: .atomic)
            }
        }
        if let path = environment["APPKIT_TESTING_ALTERNATE_EXPORT"] {
            try JSONEncoder().encode(probes).write(to: URL(fileURLWithPath: path), options: .atomic)
        }
        if let path = environment["APPKIT_TESTING_EXPORT"] {
            try JSONEncoder().encode(runs).write(to: URL(fileURLWithPath: path), options: .atomic)
        }
    }

    private func exercise(_ fault: Fault, monitor: DesktopMonitor) throws -> Run {
        let controller = TaskForm(fault: fault)
        let host = try monitor.mount(controller, size: TaskForm.size)
        defer { host.close() }
        try monitor.check()
        var run = Run(fault: fault)
        func feedback() throws -> String? {
            try host.byRole(.staticText, identifier: "feedback").read().value
        }
        func value(_ field: String) throws -> String? {
            try host.byRole(.textField, name: field).read().value
        }
        run.record("ready", try feedback())
        run.record("task.count", String(try host.byRole(.textField, name: "Task").all().count))
        run.record("notes.count", String(try host.byRole(.textField, name: "Notes").all().count))
        run.record("pin.count", String(try host.byRole(.checkBox, name: "Pin").all().count))
        run.record("task.initial", try value("Task"))
        run.record("notes.initial", try value("Notes"))
        run.record("submit.label", try host.byRole(.button, identifier: "submit").atMostOne()?.atLookup.name)
        run.record(
            "submit.checkboxCount", String(try host.byRole(.checkBox, identifier: "submit").all().count))
        let buttons = try host.byRole(.button, name: "Add task").all()
        run.record("submit.count", String(buttons.count))
        guard buttons.count == 1 else { return run }
        let submit = try host.byRole(.button, name: "Add task").exactlyOne()
        run.record("submit.enabled", String(submit.atLookup.isEnabled))
        guard submit.atLookup.isEnabled else { return run }

        let pin = try host.byRole(.checkBox, name: "Pin").exactlyOne()
        run.record("pin.before", pin.atLookup.value)
        do {
            try pin.press(requiringCenterHit: true)
        } catch let error as AppKitTestError where error.reason == .notHittable {
            // Compare the unchanged state of a missed click. The independent
            // contract will reject this for every other geometry.
        }
        run.record("pin.after", try host.byRole(.checkBox, name: "Pin").read().value)
        run.record("pin.action", try feedback())
        run.pinMouseDowns = try host.byRole(.staticText, identifier: "pinPointer").read().value
        try monitor.check()
        try host.byRole(.textField, name: "Task").exactlyOne().focus()
        try host.typePrintableASCII("bookk")
        run.record("task.typed", try value("Task"))
        run.record("edits.typed", try feedback())
        try host.pressKey(.delete)
        run.record("task.edited", try value("Task"))
        run.record("notes.untouched", try value("Notes"))
        run.record("edits", try feedback())
        try monitor.check()
        try submit.press(requiringCenterHit: true)
        run.mouseDowns = try host.byRole(.staticText, identifier: "pointer").read().value
        run.record("feedback", try feedback())
        try host.typePrintableASCII("zz")
        run.record("task.afterFocus", try value("Task"))
        run.record("notes.afterFocus", try value("Notes"))
        try host.pressKey(.tab, modifiers: .shift)
        try host.typePrintableASCII("x")
        run.record("task.backTab", try value("Task"))
        run.record("notes.backTab", try value("Notes"))
        try host.pressKey(.tab)
        try host.typePrintableASCII("y")
        run.record("task.tab", try value("Task"))
        run.record("notes.tab", try value("Notes"))
        let editors = try host.byRole(.textArea, name: "Details").all()
        run.record("details.count", String(editors.count))
        let details = try host.byRole(.textArea, name: "Details").exactlyOne()
        run.record("details.initial", details.atLookup.value)
        try details.focus()
        try host.typePrintableASCII("one")
        try host.pressKey(.return)
        run.record("details.return", try host.byRole(.textArea, name: "Details").read().value)
        try host.typePrintableASCII("two")
        run.record("details.complete", try host.byRole(.textArea, name: "Details").read().value)
        try host.checkIsolation()
        try monitor.check()
        return run
    }
}
