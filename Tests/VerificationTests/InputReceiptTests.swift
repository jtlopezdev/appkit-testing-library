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
