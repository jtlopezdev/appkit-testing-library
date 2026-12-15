import Testing

func simulated(_ lane: Lane) -> [Run] {
    Fault.allCases.map { fault in
        var run = expected(fault)
        if fault.workflow == .form && run.checks.contains(where: { $0.key == "pin.before" }) {
            run.pinMouseDowns = lane == .visible ? "1" : "0"
        }
        if fault.workflow == .settings {
            run.previewRoute = lane == .hidden ? "Press 1, double 0" : "Press 0, double 1"
        }
        if fault == .pickerHealthy {
            if lane == .hidden {
                run.pickerHandlers = PickerHandlerProbe(
                    checks: run.checks, openMouseDowns: "1", clearMouseDowns: "1",
                    selection: "0", opened: "Opened 2 Personal")
            }
            run.boundarySelection = lane == .hidden ? "none" : "0"
            run.boundaryMouseDowns = lane == .hidden ? "0" : "1"
            run.boundaryOutcome = "Opened 2 Personal"
        }
        if fault.workflow == .archive {
            run.windowMouseDowns = lane == .hidden ? "0" : "3"
            if lane == .visible {
                run.visibleFill =
                    fault == .stuckHighlight
                    ? ["light", "blue", "blue", "blue"] : Array(repeating: "light", count: 4)
            }
            if fault == .archiveHealthy {
                run.undo =
                    lane == .hidden
                    ? UndoProbe(route: "1 undo, 0 intercepted", result: "Restored Invoice")
                    : UndoProbe(route: "0 undo, 1 intercepted", result: "Archived 2 Invoice")
            }
        }
        if fault.workflow == .draft {
            run.draftKeys = lane == .hidden ? draftKeySequence : functionOnlyDraftKeySequence
            if lane == .hidden { run.functionOnlyDraftKeys = functionOnlyDraftKeySequence }
            if fault == .draftHealthy {
                run.menu =
                    lane == .hidden
                    ? MenuProbe(answer: false, effect: "1 responder, 0 menu")
                    : MenuProbe(answer: nil, effect: "1 responder, 1 menu")
            }
        }
        if fault == .scheduleHealthy { run.nativeControls = expectedNativeControls(lane) }
        if fault.workflow == .gallery { run.windowMouseDowns = lane == .hidden ? "0" : "8" }
        if fault.workflow == .label { run.windowMouseDowns = lane == .hidden ? "0" : "6" }
        if fault.workflow == .roster { run.windowMouseDowns = lane == .hidden ? "0" : "4" }
        run.alternateHistories = expectedAlternates(fault, lane)
        run.historyRoute = expectedHistoryRoute(fault, lane)
        run.labelRoute = expectedLabelRoute(fault, lane)
        run.shortcutRoute = expectedShortcutRoute(fault, lane)
        run.revisionRoute = expectedRevisionRoute(fault, lane)
        if fault == .orderHealthy { run.prefilledField = expectedPrefilledField(lane) }
        if fault == .shortcutsHealthy {
            run.linkRoute = lane == .hidden ? "1 link, 0 intercepted" : "0 link, 1 intercepted"
        }
        if run.checks.contains(where: {
            [
                "feedback", "press.outcome", "draft.saved", "queue.outcome", "schedule.receipt",
                "confirm.result", "click.effect", "contact.open", "revision.receipt",
                "label.receipt", "estimate.receipt", "ship.receipt", "history.receipt", "roster.receipt",
            ].contains($0.key)
        }) {
            run.mouseDowns = lane == .hidden ? "0" : "1"
        }
        return run
    }
}

struct ContractTests {
    @Test func parentAndArrowHitChecksAreIndependentOfEachOtherAndTheValue() {
        let visible = expectedNativeControls(.visible)
        #expect(visible.contains(Check("stepper.hittable", "false")))
        #expect(visible.contains(Check("up.hittable", "true")))
        #expect(visible.contains(Check("down.hittable", "true")))
        #expect(visible.contains(Check("pointer.afterTeam", "1 up, 1 down, 1 segment")))
        #expect(
            expectedNativeControls(.hidden).contains(Check("pointer.afterTeam", "0 up, 0 down, 0 segment")))
    }

    @Test func aStatusLabelCannotStandInForTheVisibleButtonColor() throws {
        let hidden = simulated(.hidden)
        let visible = simulated(.visible)
        let index = try #require(hidden.firstIndex { $0.fault == .stuckHighlight })
        var local = hidden
        local[index].visibleFill = visible[index].visibleFill
        #expect(throws: Discrepancy.self) { try compare(hidden: local, visible: visible) }
        for bad: [String]? in [
            nil, [], ["light", "blue", "blue"], ["light", "light", "light", "light"],
            ["light", "ambiguous", "blue", "blue"],
        ] {
            var external = visible
            external[index].visibleFill = bad
            #expect(throws: Discrepancy.self) { try compare(hidden: hidden, visible: external) }
        }
    }

    @Test func aDeclinedShortcutMustRetainBothItsSideEffectAndTheMenuResult() throws {
        let hidden = simulated(.hidden)
        let visible = simulated(.visible)
        let index = try #require(hidden.firstIndex { $0.fault == .draftHealthy })
        for bad: MenuProbe? in [
            nil, MenuProbe(answer: true, effect: "1 responder, 0 menu"),
            MenuProbe(answer: false, effect: "0 responder, 0 menu"),
            MenuProbe(answer: nil, effect: "1 responder, 0 menu"),
        ] {
            var local = hidden
            local[index].menu = bad
            #expect(throws: Discrepancy.self) { try compare(hidden: local, visible: visible) }
            var external = visible
            external[index].menu = bad
            #expect(throws: Discrepancy.self) { try compare(hidden: hidden, visible: external) }
        }
    }

    @Test func draftEventsIncludeOneReleaseImmediatelyFollowingEveryPress() throws {
        for sequence in [draftKeySequence, functionOnlyDraftKeySequence] {
            let events = sequence.split(separator: " ")
            try #require(events.count == 26)
            for pair in stride(from: 0, to: events.count, by: 2) {
                #expect(events[pair].first == "D")
                #expect(events[pair + 1].first == "U")
                #expect(events[pair].dropFirst() == events[pair + 1].dropFirst())
            }
        }
    }

    @Test func matchingButIncorrectKeyEventsFailEvenAfterASuccessfulSave() throws {
        let hidden = simulated(.hidden)
        let visible = simulated(.visible)
        let index = try #require(hidden.firstIndex { $0.fault == .draftHealthy })
        let checks = hidden[index].checks
        let shiftTab = try #require(checks.firstIndex { $0.key == "keys.shiftTab" })
        #expect(checks[shiftTab] == Check("keys.shiftTab", "2 D48/2/25/25 U48/2/25/25"))
        for bad in ["2 D48/2/25/25", "2 D48/0/9/9 U48/0/9/9", "1 D48/2/25/25 U48/2/25/25"] {
            var local = hidden
            var external = visible
            local[index].checks[shiftTab] = Check("keys.shiftTab", bad)
            external[index].checks[shiftTab] = Check("keys.shiftTab", bad)
            #expect(throws: Discrepancy.self) { try compare(hidden: local, visible: external) }
        }
    }

    @Test func visibleActivationAndQuietRefusalNeedSeparateEffects() throws {
        let hidden = simulated(.hidden)
        let visible = simulated(.visible)
        let index = try #require(hidden.firstIndex { $0.fault == .scheduleHealthy })
        for lane in [Lane.hidden, .visible] {
            let original = expectedNativeControls(lane)
            let other = expectedNativeControls(lane == .hidden ? .visible : .hidden)
            var changed = original
            changed[1] = Check(changed[1].key, "0")
            for bad: [Check]? in [
                nil, [], other, changed, Array(original.dropFirst()), original + [original[0]],
            ] {
                var local = hidden
                var external = visible
                if lane == .hidden {
                    local[index].nativeControls = bad
                } else {
                    external[index].nativeControls = bad
                }
                #expect(throws: Discrepancy.self) { try compare(hidden: local, visible: external) }
            }
        }
    }

    @Test func theAlternateArrowRunIsRequiredAndCannotReplaceEitherOriginal() throws {
        let hidden = simulated(.hidden)
        let visible = simulated(.visible)
        let index = try #require(hidden.firstIndex { $0.fault == .draftHealthy })
        try compare(hidden: hidden, visible: visible)
        for bad in [nil, "", draftKeySequence] {
            var local = hidden
            local[index].functionOnlyDraftKeys = bad
            #expect(throws: Discrepancy.self) { try compare(hidden: local, visible: visible) }
        }
        var local = hidden
        local[index].draftKeys = visible[index].draftKeys
        #expect(throws: Discrepancy.self) { try compare(hidden: local, visible: visible) }
        var external = visible
        external[index].draftKeys = hidden[index].draftKeys
        #expect(throws: Discrepancy.self) { try compare(hidden: hidden, visible: external) }
    }

    @Test func changedKeyCodesOrMissingModifiersFailEvenWhenTheFinalTextMatches() throws {
        let local = simulated(.hidden)
        let external = simulated(.visible)
        let index = try #require(local.firstIndex { $0.fault == .draftHealthy })
        for missing in [nil, "", String(draftKeySequence.dropFirst())] {
            var hidden = local
            var visible = external
            hidden[index].draftKeys = missing
            visible[index].draftKeys = missing
            #expect(throws: Discrepancy.self) { try compare(hidden: hidden, visible: external) }
            #expect(throws: Discrepancy.self) { try compare(hidden: local, visible: visible) }
            #expect(throws: Discrepancy.self) { try compare(hidden: hidden, visible: visible) }
        }
    }

    @Test func aMissingOrDuplicatedMouseProbeCannotStandInForIndependentInput() throws {
        var local = simulated(.hidden)
        let external = simulated(.visible)
        let picker = try #require(local.firstIndex { $0.fault == .pickerHealthy })
        let original = try #require(local[picker].pickerHandlers)
        for invalid: PickerHandlerProbe? in [
            nil,
            PickerHandlerProbe(
                checks: original.checks, openMouseDowns: "0", clearMouseDowns: "0",
                selection: "none", opened: original.opened),
            PickerHandlerProbe(
                checks: Array(original.checks.dropLast()), openMouseDowns: "1",
                clearMouseDowns: "1", selection: "0", opened: original.opened),
        ] {
            local[picker].pickerHandlers = invalid
            #expect(throws: Discrepancy.self) { try compare(hidden: local, visible: external) }
        }
        local[picker].pickerHandlers = original
        let archive = try #require(local.firstIndex { $0.fault == .archiveHealthy })
        let undo = local[archive].undo
        for wrong in [nil, external[archive].undo, UndoProbe(route: undo?.route, result: "Inbox")] {
            local[archive].undo = wrong
            #expect(throws: Discrepancy.self) { try compare(hidden: local, visible: external) }
        }
        local[archive].undo = undo
        for index in local.indices where local[index].fault.workflow == .archive {
            var visible = external
            visible[index].windowMouseDowns = local[index].windowMouseDowns
            #expect(throws: Discrepancy.self) { try compare(hidden: local, visible: visible) }
        }
        try compare(hidden: local, visible: external)
    }

    @Test func everyFaultHasADifferentExplanationFromTheHealthyRun() throws {
        for fault in Fault.allCases where fault != fault.workflow.baseline {
            let healthy = expected(fault.workflow.baseline).checks
            let observed = expected(fault).checks
            #expect(!observed.isEmpty)
            #expect(observed.first == healthy.first)
            #expect(observed.count <= healthy.count)
            #expect(zip(observed, healthy).contains { $0 != $1 })
        }
    }

    @Test func aPointerOnlyGapIsMeasuredOutsideThePairedObservations() throws {
        let local = simulated(.hidden)
        var external = simulated(.visible)
        let index = try #require(local.firstIndex { $0.fault == .pickerHealthy })
        #expect(local[index].boundarySelection == "none")
        #expect(external[index].boundarySelection == "0")
        #expect(local[index].checks == external[index].checks)
        let withheld = external[index].boundaryMouseDowns
        external[index].boundaryMouseDowns = "0"
        #expect(throws: Discrepancy.self) { try compare(hidden: local, visible: external) }
        external[index].boundaryMouseDowns = withheld
        external[index].boundaryOutcome = "Opened 3 Personal"
        #expect(throws: Discrepancy.self) { try compare(hidden: local, visible: external) }
        external[index].boundaryOutcome = "Opened 2 Personal"
        for falseAgreement in [nil, local[index].boundarySelection, "1"] {
            external[index].boundarySelection = falseAgreement
            #expect(throws: Discrepancy.self) { try compare(hidden: local, visible: external) }
        }
    }

    @Test func agreementOnTheWrongPersonCannotPassTheContract() throws {
        var local = simulated(.hidden)
        var external = simulated(.visible)
        let index = try #require(local.firstIndex { $0.fault == .pickerHealthy })
        let key = "return.outcome"
        let step = try #require(local[index].checks.firstIndex { $0.key == key })
        #expect(local[index].checks[step].value == "Opened 1 Work")
        local[index].checks[step] = Check(key, "Opened 1 Personal")
        external[index].checks[step] = local[index].checks[step]
        #expect(throws: Discrepancy.self) { try compare(hidden: local, visible: external) }
    }

    @Test func observationsCompareExactTextBytesRatherThanCanonicalEquivalence() {
        #expect(Check("selection", "é") != Check("selection", "e\u{301}"))
    }

    @Test func aDoubleClickCannotMasqueradeAsAnAccessibilityActionOrViceVersa() throws {
        let hidden = simulated(.hidden)
        let visible = simulated(.visible)
        for index in hidden.indices where hidden[index].fault.workflow == .settings {
            for bad in [nil, "Press 0, double 0", "Press 1, double 1"] {
                var local = hidden
                local[index].previewRoute = bad
                #expect(throws: Discrepancy.self) { try compare(hidden: local, visible: visible) }
                var external = visible
                external[index].previewRoute = bad
                #expect(throws: Discrepancy.self) { try compare(hidden: hidden, visible: external) }
            }
            var swapped = visible
            swapped[index].previewRoute = hidden[index].previewRoute
            #expect(throws: Discrepancy.self) { try compare(hidden: hidden, visible: swapped) }
        }
    }

    @Test func acceptsOnlyCompleteOrderedResults() throws {
        let all = simulated(.hidden)
        try compare(hidden: all, visible: simulated(.visible))
        for bad in [[], Array(all.dropFirst()), all + [all[0]], Array(all.reversed())] {
            #expect(throws: Discrepancy.self) { try compare(hidden: bad, visible: bad) }
        }
    }

    @Test func aCommonBugOrMissingObservationIsNotAgreement() throws {
        let all = simulated(.hidden)
        var broken = simulated(.visible)
        broken[0].checks.removeLast()
        #expect(throws: Discrepancy.self) { try compare(hidden: broken, visible: broken) }
        #expect(throws: Discrepancy.self) { try compare(hidden: all, visible: broken) }
        var invalidLocal = all
        invalidLocal[0].checks.removeLast()
        #expect(throws: Discrepancy.self) { try compare(hidden: invalidLocal, visible: simulated(.visible)) }
    }

    @Test func aMissedFaultOrAnUnrelatedDifferenceMustFailBothLanes() throws {
        let all = simulated(.hidden)
        for index in all.indices where all[index].fault != all[index].fault.workflow.baseline {
            let baseline = all[index].fault.workflow.baseline
            var missed = all
            missed[index].checks = expected(baseline).checks
            var other = simulated(.visible)
            other[index].checks = expected(baseline).checks
            #expect(throws: Discrepancy.self) { try compare(hidden: missed, visible: other) }
            var unrelated = all
            unrelated[index].checks[0] = Check("ready", "app launch failed")
            other[index].checks = unrelated[index].checks
            #expect(throws: Discrepancy.self) { try compare(hidden: unrelated, visible: other) }
        }
    }
}

extension ContractTests {
    @Test func missingValuesNeverEqualLiteralText() {
        var run = Run(fault: .healthy)
        run.record("label", nil)
        run.record("label", "<absent>")
        #expect(run.checks[0] != run.checks[1])
    }

    @Test func detectsDuplicatedAndSwappedLanesEvenWhenSharedChecksMatch() throws {
        let local = simulated(.hidden)
        let external = simulated(.visible)
        try compare(hidden: local, visible: external)
        #expect(throws: Discrepancy.self) { try compare(hidden: local, visible: local) }
        #expect(throws: Discrepancy.self) { try compare(hidden: external, visible: external) }
        #expect(throws: Discrepancy.self) { try compare(hidden: external, visible: local) }
    }

    @Test func distinctFaultSignaturesAndStableCheckpoints() throws {
        let runs = Fault.allCases.map(expected)
        #expect(runs.count == 138)
        let shortcuts = runs.filter { $0.fault.workflow == .shortcuts }
        #expect(shortcuts.flatMap(\.checks).count == 203)
        #expect(
            shortcuts.first?.checks.map(\.key) == [
                "shortcuts.title", "review.count", "save.count", "copy.count", "dismiss.count", "typed.title",
                "review.before", "review.event", "review.effect", "review.title", "save.before", "save.event",
                "save.effect", "save.title", "copy.before", "copy.event", "copy.effect", "copy.original",
                "escape.before", "escape.event", "escape.effect", "escape.title", "flag.before",
                "flag.event", "flag.effect", "windows.shortcuts", "click.before", "click.effect",
                "click.title",
            ])
        #expect(shortcuts.allSatisfy { $0.checks.map(\.key) == shortcuts.first?.checks.map(\.key) })
        let orders = runs.filter { $0.fault.workflow == .order }
        #expect(orders.flatMap(\.checks).count == 312)
        #expect(
            orders.first?.checks.map(\.key) == [
                "order.ready", "quantity.count", "reference.count", "confirm.count", "initial.quantity",
                "initial.reference", "initial.note", "initial.validation", "initial.commit", "initial.review",
                "zero.quantity", "zero.edits", "zero.commit", "rejected.quantity", "rejected.validation",
                "rejected.commit", "cleared.quantity", "cleared.reference", "cleared.edits",
                "corrected.quantity",
                "corrected.reference", "corrected.edits", "corrected.commit", "tab.validation", "tab.commit",
                "tab.reference", "typed.quantity", "typed.reference", "typed.note", "typed.edits",
                "typed.review",
                "return.review", "return.reference", "return.result", "confirm.result", "confirm.commit",
                "confirm.review", "append.before", "append.after",
            ])
        let schedules = runs.filter { $0.fault.workflow.rawValue == "schedule" }
        #expect(schedules.flatMap(\.checks).count == 168)
        #expect(
            schedules.first?.checks.map(\.key) == [
                "schedule.ready", "daily.count", "weekly.count", "notify.count", "apply.count",
                "copies.count", "audience.count", "copies.enabled", "up.enabled", "down.enabled",
                "copies.value", "mine.value", "team.value",
                "initial.daily", "initial.weekly", "initial.notify", "initial.changes",
                "weekly.daily", "weekly.weekly", "weekly.change", "first.notify", "first.change",
                "second.notify", "second.change", "third.notify", "third.change", "before.apply",
                "schedule.receipt",
            ])
        let transfers = runs.filter { $0.fault.workflow.rawValue == "transfer" }
        #expect(transfers.flatMap(\.checks).count == 459)
        let selections = [
            "initial", "down1", "down2", "down3", "down4", "down5", "down6", "down7",
            "extend", "extendAgain", "contract",
        ].flatMap { step in
            [step + ".selection", step + ".names", step + ".feedback"]
        }
        let transferKeys =
            [
                "transfer.ready", "documents.count", "folders.count", "queue.count", "documents.rows",
            ] + selections + [
                "folders.initial", "folders.initialSelection", "folders.initialPath",
                "folders.expanded", "folders.expandedSelection", "folders.expandedPath",
                "folders.chosen", "folders.chosenSelection", "folders.chosenPath",
                "documents.beforeQueue", "queue.before", "queue.outcome", "documents.afterQueue",
            ]
        #expect(transfers.first?.checks.map(\.key) == transferKeys)
        let drafts = runs.filter { $0.fault.workflow.rawValue == "draft" }
        #expect(drafts.flatMap(\.checks).count == 477)
        #expect(drafts.dropFirst().allSatisfy { $0.checks.count == 40 })
        #expect(
            drafts.first?.checks.map(\.key) == [
                "draft.ready", "draft.count", "save.count", "draft.initial",
                "end.text", "end.selection", "end.edits", "left.text", "left.selection", "left.edits",
                "mark.text", "mark.selection", "mark.edits", "pair.text", "pair.selection", "pair.edits",
                "replace.text", "replace.selection", "replace.edits", "delete.text", "delete.selection",
                "delete.edits",
                "append.text", "append.selection", "append.edits", "word.text", "word.selection",
                "word.edits",
                "tag.text", "tag.selection", "tag.edits", "windows.editor", "review.before",
                "review.shortcut",
                "review.result", "review.text", "windows.review", "save.before", "draft.saved",
                "draft.afterSave",
                "windows.declined", "keys.tab", "keys.shiftTab", "keys.delete", "keys.escape", "keys.return",
                "keys.left",
                "keys.right", "keys.up", "keys.down", "keys.home", "keys.end", "keys.forwardDelete",
                "keys.optionDelete", "keys.optionForwardDelete", "keys.shiftReturn", "keys.optionReturn",
                "keys.shiftHome", "keys.shiftEnd", "keys.extend", "keys.shiftDelete",
            ] + (32...126).map { "ascii.\($0)" } + ["windows.sample"])
        let archive = runs.filter { $0.fault.workflow.rawValue == "archive" }
        #expect(archive.flatMap(\.checks).count == 216)
        #expect(
            archive.first?.checks.map(\.key) == [
                "archive.ready", "archive.count", "undo.count", "names.initial",
                "initial.status", "initial.phase", "initial.state", "initial.route", "initial.undo",
                "outside.status", "outside.phase", "outside.state", "outside.route", "outside.undo",
                "click.status", "click.phase", "click.state", "click.route", "click.undo",
                "inside.status", "inside.phase", "inside.state", "inside.route", "inside.undo",
                "archive.finalCount", "archive.identifierCount", "names.after",
            ])
        #expect(runs.filter { $0.fault.workflow == .settings }.flatMap(\.checks).count == 238)
        #expect(
            expected(.settingsHealthy).checks.map(\.key) == [
                "settings.ready", "alerts.count", "level.count", "preview.count", "alerts.initial",
                "level.initial", "changes.initial", "alerts.after", "alerts.effect", "level.increased",
                "level.effect", "level.restored", "level.lastEffect", "preview.before",
                "validation.initial", "warning.initial", "route.initial", "preview.outcome",
                "warning.observed", "validation.finished", "warning.finalCount", "preview.final",
                "digest.initial.title", "digest.initial.value", "digest.initial.native",
                "digest.initial.saved", "digest.on.title", "digest.on.value", "digest.on.native",
                "digest.on.saved", "digest.off.title", "digest.off.value", "digest.off.native",
                "digest.off.saved",
            ])
        #expect(runs.filter { $0.fault.workflow == .form }.flatMap(\.checks).count == 249)
        #expect(
            expected(.pickerHealthy).checks.map(\.key) == [
                "picker.ready", "search.count", "table.count", "actions.count", "open.globalCount",
                "open.count",
                "initial.filter", "initial.rows", "initial.selection", "initial.text", "initial.status",
                "empty.filter", "empty.rows", "empty.selection", "empty.text", "empty.status",
                "empty.beforeReturn", "empty.return",
                "edited.filter", "edited.rows", "edited.selection", "edited.text", "edited.status",
                "firstDown.selection", "secondDown.selection", "narrowed.filter", "narrowed.rows",
                "narrowed.selection", "narrowed.text", "narrowed.status", "narrowed.beforeReturn",
                "return.outcome",
                "up.selection", "up.outcome", "press.outcome", "press.selection",
            ])
        #expect(
            expected(.healthy).checks.map(\.key) == [
                "ready", "task.count", "notes.count", "pin.count", "task.initial", "notes.initial",
                "submit.label", "submit.checkboxCount", "submit.count", "submit.enabled", "pin.before",
                "pin.after", "pin.action", "task.typed", "edits.typed", "task.edited", "notes.untouched",
                "edits", "feedback", "task.afterFocus", "notes.afterFocus",
                "task.backTab", "notes.backTab", "task.tab", "notes.tab",
                "details.count", "details.initial", "details.return", "details.complete",
            ])
        for run in runs {
            #expect(runs.filter { $0.checks == run.checks }.count == 1)
        }
    }
}
