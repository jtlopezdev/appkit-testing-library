import XCTest

/// External process only. All observations are made through XCUIAutomation.
final class VisibleDriver: XCTestCase {
    @MainActor var archiveAudit = ArchiveAudit(blank: [], anonymous: [])

    @MainActor
    func testVisibleObservations() throws {
        continueAfterFailure = false
        rejectUIInterruptions()
        let baseline = try measureWindow("plain")
        let anonymous = try measureWindow("anonymous")
        archiveAudit = ArchiveAudit(blank: baseline, anonymous: anonymous)
        try archiveAudit.checkControls()
        print("AUDIT  Blank window issues=\(baseline.count), unnamed button detected once.")
        var runs: [Run] = []
        for fault in Fault.allCases {
            var run = try exercise(fault, plain: baseline)
            if fault.workflow == .history {
                var modes = [HistoryMode.textKit2]
                if fault == .historyHealthy { modes += [.omitRefresh1, .omitRefresh2] }
                run.alternateHistories = try modes.map { mode in
                    try HistorySample(mode, exercise(fault, mode: mode))
                }
            }
            runs.append(run)
        }
        try attach(VisibleExport(runs: runs, audit: archiveAudit))
    }

    @MainActor
    func testDesktopInput() throws {
        continueAfterFailure = false
        rejectUIInterruptions()
        try attach([exercise(.healthy)])
    }

    @MainActor
    func testCaretPlacements() throws {
        continueAfterFailure = false
        rejectUIInterruptions()
        try attach(CaretLayout.all.map { try exercisePlacement($0) })
    }

    @MainActor
    func testCheckboxCenters() throws {
        continueAfterFailure = false
        rejectUIInterruptions()
        let clicks = try CheckboxGroup.all.flatMap { try exerciseCheckboxes($0) }
        try attach(clicks)
    }

    @MainActor
    func testFittedControls() throws {
        continueAfterFailure = false
        rejectUIInterruptions()
        let clicks = try FittedGroup.all.flatMap { try exerciseFittedControls($0) }
        try attach(clicks)
    }

    private func rejectUIInterruptions() {
        addUIInterruptionMonitor(withDescription: "Require an uninterrupted input sequence") { _ in
            XCTFail("Unexpected UI blocked a reference interaction. Discard this run.")
            return false
        }
    }

    private func attach<Record: Encodable>(_ runs: Record) throws {
        let data = try JSONEncoder().encode(runs)
        let attachment = XCTAttachment(data: data, uniformTypeIdentifier: "public.json")
        attachment.name = "visible-observations"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    @MainActor
    private func exercise(_ fault: Fault, mode: HistoryMode = .textKit1, plain: [AuditObservation]? = nil)
        throws -> Run
    {
        let app = XCUIApplication()
        var arguments = ["REFERENCE_FAULT": fault.rawValue]
        if fault.workflow == .history { arguments["REFERENCE_HISTORY"] = mode.rawValue }
        app.launchEnvironment = arguments
        app.launch()
        defer { app.terminate() }
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 5))
        let window = app.windows["AppKit Reference"]
        XCTAssertTrue(window.exists || window.waitForExistence(timeout: 5), app.debugDescription)
        switch fault.workflow {
        case .archive: return try exerciseArchive(fault, in: window, app: app, plain: XCTUnwrap(plain))
        case .draft: return try exerciseDraft(fault, in: window, app: app)
        case .transfer: return try exerciseTransfer(fault, in: window, app: app)
        case .schedule: return try exerciseSchedule(fault, in: window, app: app)
        case .order: return try exerciseOrder(fault, in: window, app: app)
        case .shortcuts: return try exerciseShortcuts(fault, in: window, app: app)
        case .directory: return try exerciseDirectory(fault, in: window, app: app)
        case .gallery: return try exerciseGallery(fault, in: window, app: app)
        case .revision: return try exerciseRevision(fault, in: window, app: app)
        case .label: return try exerciseLabel(fault, in: window, app: app)
        case .estimate: return try exerciseEstimate(fault, in: window, app: app)
        case .history: return try exerciseHistory(fault, in: window, app: app)
        case .inventory: return try exerciseInventory(fault, in: window, app: app)
        case .roster: return try exerciseRoster(fault, in: window, app: app)
        case .settings: return try exerciseSettings(fault, in: window, app: app)
        case .picker: return try exercisePicker(fault, in: window, app: app)
        case .form: break
        }
        let status = window.staticTexts.matching(NSPredicate(format: "identifier == %@", "feedback"))
        let feedback = status.element
        XCTAssertTrue(feedback.exists || feedback.waitForExistence(timeout: 3), app.debugDescription)
        XCTAssertEqual(status.count, 1)

        let tasks = window.textFields.matching(NSPredicate(format: "label == %@", "Task"))
        let notes = window.textFields.matching(NSPredicate(format: "label == %@", "Notes"))
        // The checkbox uses its native title. It has no explicit AX label.
        let pins = window.checkBoxes.matching(NSPredicate(format: "title == %@", "Pin"))
        let identity = NSPredicate(format: "identifier == %@", "submit")
        let primary = window.buttons.matching(identity)
        XCTAssertLessThanOrEqual(primary.count, 1)
        let roleChanges = window.checkBoxes.matching(identity)
        let buttons = window.buttons.matching(NSPredicate(format: "label == %@", "Add task"))
        var run = Run(fault: fault)
        run.record("ready", feedback.value as? String)
        run.record("task.count", String(tasks.count))
        run.record("notes.count", String(notes.count))
        run.record("pin.count", String(pins.count))
        XCTAssertEqual(tasks.count, 1, window.debugDescription)
        XCTAssertEqual(notes.count, 1, window.debugDescription)
        XCTAssertEqual(pins.count, 1, window.debugDescription)
        let task = tasks.element
        let note = notes.element
        let pin = pins.element
        run.record("task.initial", task.value as? String)
        run.record("notes.initial", note.value as? String)
        run.record("submit.label", primary.count == 1 ? primary.element.label : nil)
        run.record("submit.checkboxCount", String(roleChanges.count))
        run.record("submit.count", String(buttons.count))
        guard buttons.count == 1 else { return run }
        let submit = buttons.element
        run.record("submit.enabled", String(submit.isEnabled))
        guard submit.isEnabled else { return run }

        run.record("pin.before", pin.value.map { String(describing: $0) })
        XCTAssertTrue(pin.isHittable)
        XCTAssertEqual(app.state, .runningForeground)
        // Exercise center tracking even when the system default prefers the indicator.
        pin.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).click()
        run.record("pin.after", pin.value.map { String(describing: $0) })
        run.record("pin.action", feedback.value as? String)
        let down = window.staticTexts.matching(NSPredicate(format: "identifier == %@", "pinPointer"))
        XCTAssertEqual(down.count, 1, window.debugDescription)
        run.pinMouseDowns = down.element.value as? String
        XCTAssertTrue(task.isHittable)
        task.click()
        XCTAssertEqual(app.state, .runningForeground)
        app.typeText("bookk")
        run.record("task.typed", task.value as? String)
        run.record("edits.typed", feedback.value as? String)
        app.typeKey(.delete, modifierFlags: [])
        run.record("task.edited", task.value as? String)
        run.record("notes.untouched", note.value as? String)
        run.record("edits", feedback.value as? String)
        XCTAssertTrue(submit.isHittable)
        submit.click()
        run.record("feedback", feedback.value as? String)
        let witness = window.staticTexts.matching(NSPredicate(format: "identifier == %@", "pointer"))
        XCTAssertEqual(witness.count, 1)
        run.mouseDowns = witness.element.value as? String
        XCTAssertEqual(app.state, .runningForeground)
        app.typeText("zz")
        run.record("task.afterFocus", task.value as? String)
        run.record("notes.afterFocus", note.value as? String)
        app.typeKey(.tab, modifierFlags: [.shift])
        app.typeText("x")
        run.record("task.backTab", task.value as? String)
        run.record("notes.backTab", note.value as? String)
        app.typeKey(.tab, modifierFlags: [])
        app.typeText("y")
        run.record("task.tab", task.value as? String)
        run.record("notes.tab", note.value as? String)
        let editors = window.textViews.matching(NSPredicate(format: "label == %@", "Details"))
        run.record("details.count", String(editors.count))
        XCTAssertEqual(editors.count, 1, window.debugDescription)
        let details = editors.element
        run.record("details.initial", details.value as? String)
        XCTAssertTrue(details.isHittable)
        details.click()
        XCTAssertEqual(app.state, .runningForeground)
        app.typeText("one")
        app.typeKey(.return, modifierFlags: [])
        run.record("details.return", details.value as? String)
        app.typeText("two")
        run.record("details.complete", details.value as? String)
        return run
    }
}
