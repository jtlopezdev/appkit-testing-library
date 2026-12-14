import AppKit
import AppKitTesting
import Testing

struct InputReceiptTests {
    @Test func desktopProbeRequiresOneEntireHealthyVisibleForm() throws {
        let run = try #require(simulated(.visible).first { $0.fault == .healthy })
        try #require(run.checks.count == 29)
        try validateDesktopProbe([run])
        let hidden = try #require(simulated(.hidden).first { $0.fault == .healthy })
        let miss = try #require(simulated(.visible).first { $0.fault == .missedCenter })
        for bad in [[], [run, run], [hidden], [miss], simulated(.visible)] {
            #expect(throws: Discrepancy.self) { try validateDesktopProbe(bad) }
        }
        for key in [\Run.mouseDowns, \Run.pinMouseDowns] {
            for value: String? in [nil, "0", "2"] {
                var incomplete = run
                incomplete[keyPath: key] = value
                #expect(throws: Discrepancy.self) { try validateDesktopProbe([incomplete]) }
            }
        }
        for index in run.checks.indices {
            var incomplete = run
            incomplete.checks.remove(at: index)
            #expect(throws: Discrepancy.self) { try validateDesktopProbe([incomplete]) }
            var changed = run
            changed.checks[index] = Check(run.checks[index].key, "incorrect")
            #expect(throws: Discrepancy.self) { try validateDesktopProbe([changed]) }
        }
        #expect(throws: Discrepancy.self) { try validate([run], lane: .visible) }
    }

    @Test func aProbeCannotSupplyAComparisonAttachmentOrViceVersa() throws {
        let file = UIManifest.Attachment(
            exportedFileName: "file.json", suggestedHumanReadableName: "visible-observations.json",
            isAssociatedWithFailure: false)
        let probe = UIManifest(testIdentifier: "VisibleDriver/testDesktopInput()", attachments: [file])
        let full = UIManifest(testIdentifier: "VisibleDriver/testVisibleObservations()", attachments: [file])
        #expect(try UIManifest.file(from: [probe], for: .desktopProbe) == "file.json")
        #expect(throws: Discrepancy.self) { try UIManifest.file(from: [probe]) }
        for bad in [[full], [probe, full], [probe, probe], []] {
            #expect(throws: Discrepancy.self) { try UIManifest.file(from: bad, for: .desktopProbe) }
        }
    }

    @Test @MainActor func aMissedCenterStillNeedsAnIndependentPinCounter() throws {
        let host = try AppKitHost(TaskForm(fault: .missedCenter), size: TaskForm.size)
        defer { host.close() }
        let pin = try host.getByRole(.checkBox, name: "Pin")
        let audited = host.byRole(.staticText, identifier: "pinPointer")
        #expect(try audited.get().value == "0")
        #expect(try !pin.geometry().isCenterHittable)
        #expect(throws: AppKitTestError.self) { try pin.press(requiringCenterHit: true) }
        #expect(try audited.get().value == "0")
        #expect(try host.getByRole(.staticText, identifier: "feedback").value == "Ready")
        try host.checkIsolation()
    }

    @Test func noInterruptionCanStandInForTheDesignedMissOrAReset() throws {
        let hidden = simulated(.hidden)
        let visible = simulated(.visible)
        let proof = try Proof(hidden: hidden, visible: visible)
        let recorded = try proof.visibleRuns()
        for i in visible.indices where visible[i].fault.workflow == .form {
            let reached = visible[i].checks.contains { $0.key == "pin.after" }
            #expect(hidden[i].pinMouseDowns == (reached ? "0" : nil))
            #expect(recorded[i].pinMouseDowns == (reached ? "1" : nil))
            for count: String? in [nil, "0", "1", "2"] {
                if count != hidden[i].pinMouseDowns {
                    var local = hidden
                    local[i].pinMouseDowns = count
                    #expect(throws: Discrepancy.self) { try compare(hidden: local, visible: visible) }
                }
                if count != visible[i].pinMouseDowns {
                    var external = visible
                    external[i].pinMouseDowns = count
                    #expect(throws: Discrepancy.self) { try compare(hidden: hidden, visible: external) }
                }
            }
        }
    }

    @Test(arguments: [true, false]) @MainActor
    func aLocalOverlayCanBlockAddWithoutDisablingItsAction(checkCenter: Bool) throws {
        // A sibling in the same content view is visible to hitTest. A separate
        // system window can obstruct the same click only in the visible run.
        let form = TaskForm(fault: .healthy)
        let host = try AppKitHost(form, size: TaskForm.size)
        defer { host.close() }
        let field = host.byRole(.textField, name: "Task")
        let notes = host.byRole(.textField, name: "Notes")
        let add = try host.getByRole(.button, name: "Add task")
        let feedback = host.byRole(.staticText, identifier: "feedback")
        let before = try add.geometry()
        try #require(before.isCenterHittable)
        try field.get().focus(requiringCenterHit: true)
        try host.typeText("bookk")
        try host.pressKey(.delete)
        #expect(try feedback.get().value == "Edited 6")
        #expect(try field.get().value == "book")
        #expect(try field.get().hasFocus())

        form.view.addSubview(NSView(frame: NSRect(x: 17, y: 18, width: 332, height: 265)))
        let covered = try add.geometry()
        #expect(covered.visibleRect == before.visibleRect)
        #expect(covered.centerHit == .missed)
        #expect(try host.getByRole(.button, name: "Add task").isEnabled)
        if checkCenter {
            let error = #expect(throws: AppKitTestError.self) { try add.press(requiringCenterHit: true) }
            #expect(error?.reason == .notHittable)
            #expect(try feedback.get().value == "Edited 6")
            #expect(try field.get().hasFocus())
        } else {
            try add.press()
            #expect(try feedback.get().value == "Added 1 book plain")
            #expect(try notes.get().hasFocus())
        }
        #expect(try host.getByRole(.staticText, identifier: "pointer").value == "0")
        #expect(try field.get().value == "book")
        #expect(try notes.get().value == "")
        try host.checkIsolation()
    }

    @Test @MainActor func editingBeforeAndAfterAddUsesFieldsWithoutAutomaticCompletion() throws {
        let form = TaskForm(fault: .resetToggle)
        let host = try AppKitHost(form, size: TaskForm.size)
        defer { host.close() }
        let fields = form.view.subviews.flatMap(\.subviews).compactMap { $0 as? NSTextField }
        let task = host.byRole(.textField, name: "Task")
        let notes = host.byRole(.textField, name: "Notes")
        let feedback = host.byRole(.staticText, identifier: "feedback")
        let pointer = host.byRole(.staticText, identifier: "pointer")

        func checkEditor(_ label: String) throws {
            let field = try #require(fields.first { $0.accessibilityLabel() == label })
            let editor = try #require(field.currentEditor() as? NSTextView)
            #expect(!field.isAutomaticTextCompletionEnabled)
            #expect(!editor.isAutomaticTextCompletionEnabled)
            #expect(field.window?.firstResponder === editor)
            #expect(try host.getByRole(.textField, name: label).isEnabled)
            #expect(try host.getByRole(.textField, name: label).hasFocus())
        }

        let pin = host.byRole(.checkBox, name: "Pin")
        try pin.get().press(requiringCenterHit: true)
        #expect(try pin.get().value == "0")
        #expect(try feedback.get().value == "Toggled")
        try task.get().focus(requiringCenterHit: true)
        try host.typeText("bookk")
        #expect(try task.get().value == "bookk")
        try host.pressKey(.delete)
        try checkEditor("Task")
        #expect(try task.get().value == "book")
        #expect(try feedback.get().value == "Edited 6")
        #expect(try notes.get().value == "")

        let add = try host.getByRole(.button, name: "Add task")
        #expect(add.isEnabled)
        try add.press(requiringCenterHit: true)
        #expect(try feedback.get().value == "Added 1 book plain")
        #expect(try pointer.get().value == "0")
        try checkEditor("Notes")
        try host.typeText("zz")
        #expect(try task.get().value == "book")
        #expect(try notes.get().value == "zz")
        try host.checkIsolation()
    }

    @Test @MainActor func headingCommandsReachAnEditorWithoutAutomaticCompletion() throws {
        let pane = RevisionPane(fault: .publishedOldHeading)
        let host = try AppKitHost(pane, size: RevisionPane.size)
        defer { host.close() }
        let heading = try #require(
            pane.view.subviews.compactMap { $0 as? NSTextField }.first {
                $0.accessibilityLabel() == "Heading"
            })
        let query = host.byRole(.textField, name: "Heading")
        #expect(!heading.isAutomaticTextCompletionEnabled)
        try query.get().focus(requiringCenterHit: true)
        let editor = try #require(heading.currentEditor() as? NSTextView)
        #expect(!editor.isAutomaticTextCompletionEnabled)
        #expect(heading.window?.firstResponder === editor)
        try host.pressKey(.leftArrow, modifiers: [.command, .shift])
        try host.pressKey(.downArrow, modifiers: .command)
        #expect(try query.get().textSelection().range == NSRange(location: 7, length: 0))
        #expect(try query.get().isFocused)
        #expect(try query.get().isEnabled)
        #expect(heading.currentEditor() === editor)
        try host.checkIsolation()
    }

    @Test func headingNavigationIncludesEveryCommandBeforeTyping() throws {
        let hidden = simulated(.hidden)
        let visible = simulated(.visible)
        let i = try #require(visible.firstIndex { $0.fault == .staleMatchCount })
        let route = try #require(visible[i].revisionRoute)
        let commands = try #require(route.first { $0.key == "heading.commands" }?.value)
        let names = commands.split(separator: " ")
        try #require(names.count == 9)
        #expect(hidden[i].revisionRoute?.last == Check("heading.commands", commands))
        for removed in names.indices {
            var changed = names
            changed.remove(at: removed)
            var external = visible
            external[i].revisionRoute =
                Array(route.dropLast()) + [Check("heading.commands", changed.joined(separator: " "))]
            #expect(throws: Discrepancy.self) { try compare(hidden: hidden, visible: external) }
        }
    }

    @Test func printableUSKeysRequireBothPhasesAndThePhysicalKeyEvenForEquivalentText() throws {
        let hidden = simulated(.hidden)
        let visible = simulated(.visible)
        let i = try #require(visible.firstIndex { $0.fault == .draftHealthy })
        let keys = hidden[i].checks.filter { $0.key.hasPrefix("ascii.") }
        try #require(keys.count == 95)
        #expect(keys.map(\.key) == (32...126).map { "ascii.\($0)" })
        for (step, expected, changed) in [
            (42, "28/2/42/42", "67/0/42/42"),
            (43, "24/2/43/43", "69/0/43/43"),
            (49, "18/0/49/49", "83/0/49/49"),
            (74, "38/2/74/74", "38/1/74/106"),
        ] {
            let key = "ascii.\(step)"
            let index = try #require(hidden[i].checks.firstIndex { $0.key == key })
            let ordinal = step - 11
            #expect(hidden[i].checks[index] == Check(key, "\(ordinal) D\(expected) U\(expected)"))
            for events in ["D\(expected)", "D\(changed) U\(changed)", "D\(expected) U\(changed)"] {
                var local = hidden
                var external = visible
                local[i].checks[index] = Check(key, "\(ordinal) " + events)
                external[i].checks[index] = local[i].checks[index]
                #expect(throws: Discrepancy.self) { try compare(hidden: local, visible: external) }
            }
        }
    }
}
