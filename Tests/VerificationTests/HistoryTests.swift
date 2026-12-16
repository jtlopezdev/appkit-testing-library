import AppKit
import AppKitTesting
import Testing

@MainActor
struct HistoryTests {
    // Observe a user editing in separate turns of the event loop.
    @Test func aCorrectionAndNewBranchKeepSeparateUndoGroups() async throws {
        let view = NSTextView(usingTextLayoutManager: true)
        view.isRichText = false
        view.allowsUndo = true
        view.isAutomaticSpellingCorrectionEnabled = false
        view.setAccessibilityLabel("Caption")
        let host = try AppKitHost(view)
        defer { host.close() }
        let caption = host.byRole(.textArea, name: "Caption")
        try caption.exactlyOne().focusForEditing()
        let manager = try #require(view.undoManager)
        func state(_ text: String, _ start: Int, _ count: Int, undo: Bool, redo: Bool) throws {
            let item = try caption.exactlyOne()
            let selection = try item.textSelection()
            #expect(item.atLookup.value == text)
            #expect(selection.range == NSRange(location: start, length: count))
            #expect(manager.canUndo == undo)
            #expect(manager.canRedo == redo)
            #expect(item.atLookup.isFocused)
            try host.checkIsolation()
        }
        try host.typePrintableASCII("cat")
        try await host.waitUntil("the initial typing group closes") { manager.groupingLevel == 0 }
        try state("cat", 3, 0, undo: true, redo: false)
        try host.pressKey(.leftArrow, modifiers: .shift)
        try host.typePrintableASCII("r")
        try state("car", 3, 0, undo: true, redo: false)
        manager.undo()
        try state("cat", 3, 0, undo: true, redo: true)
        manager.redo()
        try state("car", 3, 0, undo: true, redo: false)
        manager.undo()
        try state("cat", 3, 0, undo: true, redo: true)
        try host.pressKey(.rightArrow, modifiers: .command)
        try host.typePrintableASCII("!")
        try state("cat!", 4, 0, undo: true, redo: false)
    }
}

extension HistoryTests {
    @Test func menuAndGestureRoutesCannotBeInterchanged() throws {
        let hidden = simulated(.hidden)
        let visible = simulated(.visible)
        let index = try #require(hidden.firstIndex { $0.fault == .historyHealthy })
        let local = try #require(hidden[index].historyRoute)
        let external = try #require(visible[index].historyRoute)
        #expect(local.contains(Check("backup", "AX 2 Backup")))
        #expect(external.contains(Check("backup", "Double 1 Original")))
        #expect(external.contains(Check("backup.downs", "8")))
        #expect(local.contains(Check("saved.repaint", "blue blue")))
        #expect(external.contains(Check("saved.repaint", "blue light")))
        for step in external.indices {
            var damaged = visible
            damaged[index].historyRoute?[step] =
                local[step] == external[step] ? Check("wrong", nil) : local[step]
            #expect(throws: Discrepancy.self) { try compare(hidden: hidden, visible: damaged) }
        }
    }
}

extension HistoryTests {
    @Test func everyDiscrepancyIsPreservedWhenTheHistoryIsReplayed() throws {
        let hidden = simulated(.hidden)
        let visible = simulated(.visible)
        let proof = try Proof(hidden: hidden, visible: visible)
        let external = try proof.visibleRuns()
        try proof.replay(hidden: hidden)
        var counts: [String: Int] = [:]
        var total = 0
        for (quiet, real) in zip(hidden, external) where quiet.fault.workflow == .history {
            #expect(quiet.checks == real.checks)
            let left = try #require(quiet.alternateHistories)
            let right = try #require(real.alternateHistories)
            #expect(left.count == (quiet.fault == .historyHealthy ? 3 : 1))
            #expect(left.map(\.mode) == right.map(\.mode))
            for (local, foreground) in zip(left, right) {
                #expect(local.checks.count == 36 && foreground.checks.count == 36)
                if local.mode == .omitRefresh1 {
                    #expect(local.checks == quiet.checks && foreground.checks == quiet.checks)
                    continue
                }
                for (a, b) in zip(local.checks, foreground.checks) {
                    total += 1
                    #expect(a.key == b.key)
                    guard a != b else { continue }
                    counts[a.key, default: 0] += 1
                    if a.key == "undo.preview" {
                        #expect(local.mode == .omitRefresh2)
                        #expect(a.value == "Caption car" && b.value == "Caption cat")
                    } else {
                        #expect(a.value == "3+0" && b.value == "2+1")
                    }
                }
            }
        }
        #expect(total == 288)
        let summary = try proof.historySummary()
        #expect(summary.contains("9 additional editor runs per driver"))
        #expect(summary.contains("TextKit 2 differed at 16 of 288 checkpoints"))
        #expect(
            counts == [
                "undo.selection": 7, "redo.selection": 2, "again.selection": 6, "undo.preview": 1,
            ])
    }

    @Test func substitutingTheOtherEditorsHistoryOrOmittingItFails() throws {
        let hidden = simulated(.hidden)
        let visible = simulated(.visible)
        let index = try #require(hidden.firstIndex { $0.fault == .historyHealthy })
        let original = try #require(hidden[index].alternateHistories)
        var local = hidden
        var external = visible
        for bad in [nil, [], Array(original.reversed()), visible[index].alternateHistories] {
            local[index].alternateHistories = bad
            #expect(throws: Discrepancy.self) { try compare(hidden: local, visible: visible) }
        }
        external[index].alternateHistories = original
        #expect(throws: Discrepancy.self) { try compare(hidden: hidden, visible: external) }
    }
}

extension HistoryTests {
    @Test(arguments: [Lane.hidden, .visible])
    func aHistoryDiscrepancyIdentifiesTheDriverEditorAndFirstChangedStep(_ lane: Lane) throws {
        var runs = simulated(lane)
        let index = try #require(runs.firstIndex { $0.fault == .historyHealthy })
        let sample = try #require(runs[index].alternateHistories?.last)
        try #require(sample.mode == .omitRefresh2)
        var changed = Run(fault: .historyHealthy)
        changed.mouseDowns = sample.mouseDowns
        changed.historyRoute = sample.route
        changed.checks = sample.checks
        let step = try #require(changed.checks.firstIndex { $0.key == "undo.preview" })
        let original = try #require(changed.checks[step].value)
        changed.checks[step] = Check("undo.preview", "Unexpected preview")
        changed.checks[step + 1] = Check("later", nil)
        runs[index].alternateHistories?[2] = HistorySample(sample.mode, changed)
        let error = try #require(throws: Discrepancy.self) { try validate(runs, lane: lane) }
        #expect(error.description.contains("\(lane) / historyHealthy / omitRefresh2"))
        #expect(error.description.contains("undo.preview"))
        #expect(error.description.contains(original))
        #expect(error.description.contains("Unexpected preview"))
        #expect(!error.description.contains("later"))
    }

    @Test(arguments: [Lane.hidden, .visible])
    func eachAlternateStepAndDeliveryRouteIsRequired(_ lane: Lane) throws {
        let runs = simulated(lane)
        try validate(runs, lane: lane)
        var steps = 0
        var routes = 0
        var launches = 0
        for run in runs {
            guard let alternates = run.alternateHistories else { continue }
            for (position, sample) in alternates.enumerated() {
                var copy = Run(fault: run.fault)
                copy.checks = sample.checks
                copy.mouseDowns = sample.mouseDowns
                copy.historyRoute = sample.route
                func reject(_ altered: Run, _ diagnostic: String) throws {
                    var changed = run
                    changed.alternateHistories?[position] = HistorySample(sample.mode, altered)
                    let context = "\(lane) / \(run.fault.rawValue)"
                    let error = try #require(throws: Discrepancy.self) {
                        try validateHistory(changed, lane: lane, context: context)
                    }
                    let prefix = "\(context) / \(sample.mode.rawValue) "
                    try #require(error.description.hasPrefix(prefix))
                    try #require(error.description.contains(diagnostic))
                }
                for (step, check) in copy.checks.enumerated() {
                    var changed = copy
                    changed.checks[step] = Check(check.key, (check.value ?? "") + "?")
                    try reject(changed, "check \(step + 1) expected \(check.key)")
                    steps += 1
                }
                for (step, check) in try #require(copy.historyRoute).enumerated() {
                    var changed = copy
                    changed.historyRoute?[step] = Check(check.key, nil)
                    try reject(changed, "route \(step + 1) expected \(check.key)")
                    routes += 1
                }
                copy.mouseDowns = nil
                try reject(copy, "mouse-downs")
                launches += 1
            }
        }
        #expect(steps == 324 && routes == 66 && launches == 9)
        try validate(runs, lane: lane)
    }
}
