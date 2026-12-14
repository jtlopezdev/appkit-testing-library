import Testing

func simulated(_ lane: Lane) -> [Run] {
    Fault.allCases.map { fault in
        var run = expected(fault)
        if run.checks.contains(where: { $0.key == "feedback" }) {
            run.mouseDowns = lane == .hidden ? "0" : "1"
        }
        return run
    }
}

struct ContractTests {
    @Test func everyFaultHasADifferentExplanationFromTheHealthyRun() throws {
        let healthy = expected(.healthy).checks
        for fault in Fault.allCases where fault != .healthy {
            let observed = expected(fault).checks
            #expect(!observed.isEmpty)
            #expect(observed.first == healthy.first)
            #expect(observed.count <= healthy.count)
            #expect(zip(observed, healthy).contains { $0 != $1 })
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
        for index in all.indices where all[index].fault != .healthy {
            var missed = all
            missed[index].checks = expected(.healthy).checks
            var other = simulated(.visible)
            other[index].checks = expected(.healthy).checks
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
        #expect(runs.count == 12)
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
