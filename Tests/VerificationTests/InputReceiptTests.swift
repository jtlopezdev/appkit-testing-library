import AppKit
import AppKitTesting
import Testing

struct InputReceiptTests {
    @Test @MainActor func aHiddenFieldEditorCannotClaimTheDesktopHeadingRoute() throws {
        let host = try AppKitHost(RevisionPane(fault: .missedLineStart), size: RevisionPane.size)
        defer { host.close() }
        let status = host.byRole(.staticText, identifier: "headingReady")
        let heading = host.byRole(.textField, name: "Heading")
        #expect(try status.read().value == "No heading editor")
        try heading.exactlyOne().focusForEditing(requiringCenterHit: true)
        #expect(try heading.exactlyOne().hasFocusNow())
        #expect(try status.read().value == "Inactive window")
        try host.pressKey(.tab)
        #expect(try !heading.exactlyOne().hasFocusNow())
        #expect(try host.byRole(.textField, name: "Find").exactlyOne().hasFocusNow())
        #expect(try status.read().value == "No heading editor")
        try host.checkIsolation()
    }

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

    @Test func eachForegroundSuiteRequiresItsOwnAttachment() throws {
        let file = UIManifest.Attachment(
            exportedFileName: "file.json", suggestedHumanReadableName: "visible-observations.json",
            isAssociatedWithFailure: false)
        let probe = UIManifest(testIdentifier: "VisibleDriver/testDesktopInput()", attachments: [file])
        let full = UIManifest(testIdentifier: "VisibleDriver/testVisibleObservations()", attachments: [file])
        let study = UIManifest(testIdentifier: "VisibleDriver/testCaretPlacements()", attachments: [file])
        let boxes = UIManifest(testIdentifier: "VisibleDriver/testCheckboxCenters()", attachments: [file])
        let fitted = UIManifest(testIdentifier: "VisibleDriver/testFittedControls()", attachments: [file])
        let choices: [(UIManifest, UIManifest.Test)] = [
            (fitted, .fittedStudy),
            (probe, .desktopProbe), (full, .comparison), (study, .caretStudy), (boxes, .checkboxStudy),
        ]
        for (entry, expected) in choices {
            #expect(try UIManifest.file(from: [entry], for: expected) == "file.json")
            for (other, target) in choices where target != expected {
                #expect(throws: Discrepancy.self) { try UIManifest.file(from: [other], for: expected) }
                #expect(throws: Discrepancy.self) {
                    try UIManifest.file(from: [entry, other], for: expected)
                }
            }
            for bad in [[entry, entry], []] {
                #expect(throws: Discrepancy.self) { try UIManifest.file(from: bad, for: expected) }
            }
        }
    }

    @Test @MainActor func aMissedCenterStillNeedsAnIndependentPinCounter() throws {
        let host = try AppKitHost(TaskForm(fault: .missedCenter), size: TaskForm.size)
        defer { host.close() }
        let pin = try host.byRole(.checkBox, name: "Pin").exactlyOne()
        let audited = host.byRole(.staticText, identifier: "pinPointer")
        #expect(try audited.read().value == "0")
        #expect(try !pin.geometry().isCenterHittable)
        #expect(throws: AppKitTestError.self) { try pin.press(requiringCenterHit: true) }
        #expect(try audited.read().value == "0")
        #expect(try host.byRole(.staticText, identifier: "feedback").read().value == "Ready")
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
        let add = try host.byRole(.button, name: "Add task").exactlyOne()
        let feedback = host.byRole(.staticText, identifier: "feedback")
        let before = try add.geometry()
        try #require(before.isCenterHittable)
        try field.exactlyOne().focusForEditing(requiringCenterHit: true)
        try host.typePrintableASCII("bookk")
        try host.pressKey(.delete)
        #expect(try feedback.read().value == "Edited 6")
        #expect(try field.read().value == "book")
        #expect(try field.exactlyOne().hasFocusNow())

        form.view.addSubview(NSView(frame: before.frame))
        let covered = try add.geometry()
        #expect(covered.visibleRect == before.visibleRect)
        #expect(covered.centerHit == .missed)
        #expect(try host.byRole(.button, name: "Add task").read().isEnabled)
        if checkCenter {
            let error = #expect(throws: AppKitTestError.self) { try add.press(requiringCenterHit: true) }
            #expect(error?.reason == .notHittable)
            #expect(try feedback.read().value == "Edited 6")
            #expect(try field.exactlyOne().hasFocusNow())
        } else {
            try add.press()
            #expect(try feedback.read().value == "Added 1 book plain")
            #expect(try notes.exactlyOne().hasFocusNow())
        }
        #expect(try host.byRole(.staticText, identifier: "pointer").read().value == "0")
        #expect(try field.read().value == "book")
        #expect(try notes.read().value == "")
        try host.checkIsolation()
    }

    @Test @MainActor func theMeasuredPanelBelowTaskLeavesAddReachable() throws {
        let form = TaskForm(fault: .missedCenter)
        let host = try AppKitHost(form, size: TaskForm.size)
        defer { host.close() }
        let task = host.byRole(.textField, name: "Task")
        let notes = host.byRole(.textField, name: "Notes")
        let feedback = host.byRole(.staticText, identifier: "feedback")
        let add = host.byRole(.button, name: "Add task")
        try task.exactlyOne().focusForEditing(requiringCenterHit: true)
        try host.typePrintableASCII("bookk")
        try host.pressKey(.delete)
        #expect(try task.read().value == "book")
        #expect(try feedback.read().value == "Edited 6")
        #expect(try task.exactlyOne().hasFocusNow())
        // Reproduce the footprint recorded by XCUITest without opening a panel.
        let footprint = NSRect(x: 17, y: 18, width: 332, height: 265)
        try #require(try task.exactlyOne().geometry().frame.minY > footprint.maxY)
        form.view.addSubview(NSView(frame: footprint))
        try #require(try add.read().isEnabled)
        try #require(try add.exactlyOne().geometry().isCenterHittable)
        try add.exactlyOne().press(requiringCenterHit: true)
        #expect(try feedback.read().value == "Added 1 book plain")
        #expect(try notes.exactlyOne().hasFocusNow())
        try host.typePrintableASCII("zz")
        #expect(try task.read().value == "book")
        #expect(try notes.read().value == "zz")
        #expect(try host.byRole(.staticText, identifier: "pointer").read().value == "0")
        try host.checkIsolation()
    }

    @Test @MainActor func shortcutsKeepTheSameDraftEditorWithoutAutomaticCompletion() throws {
        let pane = ShortcutPane(fault: .duplicateShortcutCopy)
        let host = try AppKitHost(pane, size: ShortcutPane.size)
        defer { host.close() }
        let field = try #require(
            pane.view.subviews.compactMap { $0 as? NSTextField }.first {
                $0.accessibilityLabel() == "Draft title"
            })
        let title = host.byRole(.textField, name: "Draft title")
        try title.exactlyOne().focusForEditing(requiringCenterHit: true)
        let editor = try #require(field.currentEditor() as? NSTextView)
        #expect(!field.isAutomaticTextCompletionEnabled)
        #expect(!editor.isAutomaticTextCompletionEnabled)
        try host.typePrintableASCII("memo")

        func check(_ id: String, _ expected: String) throws {
            #expect(try host.byRole(.staticText, identifier: id).read().value == expected)
            #expect(try title.read().value == "memo")
            #expect(try title.read().isEnabled)
            #expect(try title.exactlyOne().hasFocusNow())
            #expect(field.currentEditor() === editor)
            #expect(field.window?.firstResponder === editor)
            #expect(!editor.isAutomaticTextCompletionEnabled)
            try host.checkIsolation()
        }
        try check("review", "No review")
        #expect(try host.byRole(.button, name: "Review").exactlyOne().performKeyEquivalent(.return))
        try check("review", "Reviewed 1 memo")
        #expect(try host.byRole(.button, name: "Save").exactlyOne().performKeyEquivalent(command: "s"))
        try check("save", "Saved 1 memo")
        #expect(try host.byRole(.button, name: "Save a copy").exactlyOne().performKeyEquivalent(command: "S"))
        try check("copy", "Copied 2 memo")
        #expect(try host.byRole(.button, name: "Dismiss").exactlyOne().performKeyEquivalent(.escape))
        try check("dismiss", "Dismissed 1")
        try check("pointer", "0")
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
            #expect(try host.byRole(.textField, name: label).read().isEnabled)
            #expect(try host.byRole(.textField, name: label).exactlyOne().hasFocusNow())
        }

        let pin = host.byRole(.checkBox, name: "Pin")
        try pin.exactlyOne().press(requiringCenterHit: true)
        #expect(try pin.read().value == "0")
        #expect(try feedback.read().value == "Toggled")
        try task.exactlyOne().focusForEditing(requiringCenterHit: true)
        try host.typePrintableASCII("bookk")
        #expect(try task.read().value == "bookk")
        try host.pressKey(.delete)
        try checkEditor("Task")
        #expect(try task.read().value == "book")
        #expect(try feedback.read().value == "Edited 6")
        #expect(try notes.read().value == "")

        let add = try host.byRole(.button, name: "Add task").exactlyOne()
        #expect(add.atLookup.isEnabled)
        try add.press(requiringCenterHit: true)
        #expect(try feedback.read().value == "Added 1 book plain")
        #expect(try pointer.read().value == "0")
        try checkEditor("Notes")
        try host.typePrintableASCII("zz")
        #expect(try task.read().value == "book")
        #expect(try notes.read().value == "zz")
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
        try query.exactlyOne().focusForEditing(requiringCenterHit: true)
        let editor = try #require(heading.currentEditor() as? NSTextView)
        #expect(!editor.isAutomaticTextCompletionEnabled)
        #expect(heading.window?.firstResponder === editor)
        try host.pressKey(.leftArrow, modifiers: [.command, .shift])
        try host.pressKey(.downArrow, modifiers: .command)
        #expect(try query.exactlyOne().textSelection().range == NSRange(location: 7, length: 0))
        #expect(try query.read().isFocused)
        #expect(try query.read().isEnabled)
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

extension InputReceiptTests {
    @Test(arguments: [false, true]) @MainActor
    func returnInTheEditorAndReturnOfferedToReviewExerciseDifferentPaths(button: Bool) throws {
        let pane = ShortcutPane(fault: .shortcutsHealthy)
        let host = try AppKitHost(pane, size: ShortcutPane.size)
        defer { host.close() }
        let title = host.byRole(.textField, name: "Draft title")
        let review = host.byRole(.button, name: "Review")
        let commit = host.byRole(.staticText, identifier: "titleCommit")
        let input = host.byRole(.staticText, identifier: "titleAtAction")
        try title.exactlyOne().focusForEditing(requiringCenterHit: true)
        try host.typePrintableASCII("memo")
        try #require(try title.read().value == "memo")
        try #require(try title.exactlyOne().textSelection().range == NSRange(location: 4, length: 0))
        #expect(try commit.read().value == "0 commits")
        #expect(try input.read().value == "No action")
        if button {
            #expect(try review.exactlyOne().performKeyEquivalent(.return))
            #expect(try host.byRole(.staticText, identifier: "review").read().value == "Reviewed 1 memo")
            #expect(try host.byRole(.staticText, identifier: "reviewEvent").read().value == "36/0/13/13")
            #expect(try commit.read().value == "0 commits")
            #expect(try input.read().value == "Review editor 4+0 | 0 commits")
            #expect(try title.exactlyOne().textSelection().range == NSRange(location: 4, length: 0))
        } else {
            try host.pressKey(.return)
            #expect(try host.byRole(.staticText, identifier: "review").read().value == "No review")
            #expect(try host.byRole(.staticText, identifier: "reviewEvent").read().value == "None")
            #expect(try commit.read().value == "1 commit memo")
            #expect(try input.read().value == "No action")
            #expect(try title.exactlyOne().textSelection().range == NSRange(location: 0, length: 4))
        }
        #expect(try title.exactlyOne().hasFocusNow())
        #expect(try title.read().isEnabled)
        #expect(try review.read().isEnabled)
        #expect(try title.read().value == "memo")
        #expect(try host.byRole(.staticText, identifier: "pointer").read().value == "0")
        try host.checkIsolation()
    }
}

extension InputReceiptTests {
    @Test func theWindowReadingsCannotBeMissingOrEquallyWrongInBothDrivers() throws {
        let hidden = simulated(.hidden)
        let visible = simulated(.visible)
        for (fault, key, count) in [
            (Fault.draftHealthy, "windows.editor", 26),
            (.draftHealthy, "windows.review", 27),
            (.draftHealthy, "windows.declined", 28),
            (.draftHealthy, "windows.sample", 258),
            (.shortcutsHealthy, "windows.shortcuts", 5),
            (.galleryHealthy, "windows.mouse", 16),
        ] {
            let i = try #require(hidden.firstIndex { $0.fault == fault })
            let j = try #require(hidden[i].checks.firstIndex { $0.key == key })
            #expect(hidden[i].checks[j] == Check(key, "\(count) matched, 0 missing, 0 different"))
            #expect(visible[i].checks[j] == hidden[i].checks[j])
            for reading in [
                "\(count - 1) matched, 1 missing, 0 different",
                "\(count - 1) matched, 0 missing, 1 different",
                "\(count - 1) matched, 0 missing, 0 different",
                "\(count + 1) matched, 0 missing, 0 different",
            ] {
                var local = hidden
                var external = visible
                local[i].checks[j] = Check(key, reading)
                external[i].checks[j] = local[i].checks[j]
                #expect(throws: Discrepancy.self) { try compare(hidden: local, visible: external) }
            }
        }
    }

    enum Recorder: CaseIterable { case key, shortcut, mouse }

    @MainActor
    @Test(arguments: Recorder.allCases)
    func theHandlersReportTheActualWindowOfEachEvent(_ recorder: Recorder) throws {
        let pane: NSViewController
        let size: NSSize
        let label: String
        switch recorder {
        case .key:
            pane = DraftPane(fault: .draftHealthy)
            size = DraftPane.size
            label = "Key sample"
        case .shortcut:
            pane = ShortcutPane(fault: .shortcutsHealthy)
            size = ShortcutPane.size
            label = "Save"
        case .mouse:
            pane = GalleryPane(fault: .galleryHealthy)
            size = GalleryPane.size
            label = "Frame A"
        }
        let host = try AppKitHost(pane, size: size)
        let other = NSView()
        let second = try AppKitHost(other)
        defer {
            host.close()
            second.close()
        }
        let receiver = try #require(pane.view.subviews.first { $0.accessibilityLabel() == label })
        let local = try #require(receiver.window)
        let foreign = try #require(other.window)
        let status = host.byRole(.staticText, identifier: "inputWindows")
        let text = try status.read().value
        #expect(text == "0 matched, 0 missing, 0 different")
        // Deliberately bypass the driver to challenge the observer. Only the
        // event window changes. All callbacks stay in these two fixtures.
        for (number, expected) in [
            (local.windowNumber, "1 matched, 0 missing, 0 different"),
            (foreign.windowNumber, "1 matched, 0 missing, 1 different"),
            (0, "1 matched, 1 missing, 1 different"),
            (local.windowNumber, "2 matched, 1 missing, 1 different"),
        ] {
            let time = ProcessInfo.processInfo.systemUptime
            switch recorder {
            case .mouse:
                let button = try #require(receiver as? FrameButton)
                let event = try #require(
                    NSEvent.mouseEvent(
                        with: .leftMouseUp, location: button.convert(.zero, to: nil), modifierFlags: [],
                        timestamp: time, windowNumber: number, context: nil, eventNumber: 0, clickCount: 1,
                        pressure: 0))
                button.mouseUp(with: event)
            case .key, .shortcut:
                let event = try #require(
                    NSEvent.keyEvent(
                        with: .keyDown, location: .zero, modifierFlags: .command,
                        timestamp: time, windowNumber: number, context: nil,
                        characters: "s", charactersIgnoringModifiers: "s", isARepeat: false, keyCode: 1))
                if recorder == .key {
                    receiver.keyDown(with: event)
                } else {
                    let handled = receiver.performKeyEquivalent(with: event)
                    try #require(handled)
                }
            }
            let actual = try status.read().value
            #expect(actual == expected)
        }
        try host.checkIsolation()
        try second.checkIsolation()
    }
}
