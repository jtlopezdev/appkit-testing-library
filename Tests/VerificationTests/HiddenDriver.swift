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

        // A new fixture preserves the original focus-only negative control.
        let beforeOrder = audit?.count
        let order = try exerciseOrder(.orderHealthy, monitor: monitor, noteInput: .centerCaret)
        try validateCenterOrder(order)
        if let audit, let beforeOrder, audit.count != beforeOrder + 1 {
            throw Discrepancy("Missing independent center caret fixture.")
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
        if let path = environment["APPKIT_TESTING_ORDER_EXPORT"] {
            try JSONEncoder().encode(order).write(to: URL(fileURLWithPath: path), options: .atomic)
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
            try host.getByRole(.staticText, identifier: "feedback").value
        }
        func value(_ field: String) throws -> String? {
            try host.getByRole(.textField, name: field).value
        }
        run.record("ready", try feedback())
        run.record("task.count", String(try host.queryAllByRole(.textField, name: "Task").count))
        run.record("notes.count", String(try host.queryAllByRole(.textField, name: "Notes").count))
        run.record("pin.count", String(try host.queryAllByRole(.checkBox, name: "Pin").count))
        run.record("task.initial", try value("Task"))
        run.record("notes.initial", try value("Notes"))
        run.record("submit.label", try host.queryByRole(.button, identifier: "submit")?.name)
        run.record(
            "submit.checkboxCount", String(try host.queryAllByRole(.checkBox, identifier: "submit").count))
        let buttons = try host.queryAllByRole(.button, name: "Add task")
        run.record("submit.count", String(buttons.count))
        guard buttons.count == 1 else { return run }
        let submit = try host.getByRole(.button, name: "Add task")
        run.record("submit.enabled", String(submit.isEnabled))
        guard submit.isEnabled else { return run }

        let pin = try host.getByRole(.checkBox, name: "Pin")
        run.record("pin.before", pin.value)
        do {
            try pin.press(requiringCenterHit: true)
        } catch let error as AppKitTestError where error.reason == .notHittable {
            // Compare the unchanged state of a missed click. The independent
            // contract will reject this for every other geometry.
        }
        run.record("pin.after", try host.getByRole(.checkBox, name: "Pin").value)
        run.record("pin.action", try feedback())
        run.pinMouseDowns = try host.getByRole(.staticText, identifier: "pinPointer").value
        try monitor.check()
        try host.getByRole(.textField, name: "Task").focus()
        try host.typeText("bookk")
        run.record("task.typed", try value("Task"))
        run.record("edits.typed", try feedback())
        try host.pressKey(.delete)
        run.record("task.edited", try value("Task"))
        run.record("notes.untouched", try value("Notes"))
        run.record("edits", try feedback())
        try monitor.check()
        try submit.press(requiringCenterHit: true)
        run.mouseDowns = try host.getByRole(.staticText, identifier: "pointer").value
        run.record("feedback", try feedback())
        try host.typeText("zz")
        run.record("task.afterFocus", try value("Task"))
        run.record("notes.afterFocus", try value("Notes"))
        try host.pressKey(.shiftTab)
        try host.typeText("x")
        run.record("task.backTab", try value("Task"))
        run.record("notes.backTab", try value("Notes"))
        try host.pressKey(.tab)
        try host.typeText("y")
        run.record("task.tab", try value("Task"))
        run.record("notes.tab", try value("Notes"))
        let editors = try host.queryAllByRole(.textArea, name: "Details")
        run.record("details.count", String(editors.count))
        let details = try host.getByRole(.textArea, name: "Details")
        run.record("details.initial", details.value)
        try details.focus()
        try host.typeText("one")
        try host.pressKey(.return)
        run.record("details.return", try host.getByRole(.textArea, name: "Details").value)
        try host.typeText("two")
        run.record("details.complete", try host.getByRole(.textArea, name: "Details").value)
        try host.checkIsolation()
        try monitor.check()
        return run
    }
}
