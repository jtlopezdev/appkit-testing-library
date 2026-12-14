import Testing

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
        let all = Fault.allCases.map(expected)
        try compare(hidden: all, visible: all)
        for bad in [[], Array(all.dropFirst()), all + [all[0]], Array(all.reversed())] {
            #expect(throws: Discrepancy.self) { try compare(hidden: bad, visible: bad) }
        }
    }

    @Test func aCommonBugOrMissingObservationIsNotAgreement() throws {
        let all = Fault.allCases.map(expected)
        var broken = all
        broken[0].checks.removeLast()
        #expect(throws: Discrepancy.self) { try compare(hidden: broken, visible: broken) }
        #expect(throws: Discrepancy.self) { try compare(hidden: all, visible: broken) }
        #expect(throws: Discrepancy.self) { try compare(hidden: broken, visible: all) }
    }

    @Test func aMissedFaultOrAnUnrelatedDifferenceMustFailBothLanes() throws {
        let all = Fault.allCases.map(expected)
        for index in all.indices where all[index].fault != .healthy {
            var missed = all
            missed[index].checks = expected(.healthy).checks
            #expect(throws: Discrepancy.self) { try compare(hidden: missed, visible: missed) }
            var unrelated = all
            unrelated[index].checks[0] = Check("ready", "app launch failed")
            #expect(throws: Discrepancy.self) { try compare(hidden: unrelated, visible: unrelated) }
        }
    }
}
