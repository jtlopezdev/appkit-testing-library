import Testing

struct EditingContractTests {
    @Test func centerInsertionPreservesTheOriginalUnicodeAndSelectAllAffectsTheWholeNote() throws {
        let healthy = expected(.labelHealthy).checks
        #expect(healthy.count == 38)
        #expect(healthy.contains(Check("sender.caret", "4+0")))
        #expect(healthy.contains(Check("route.caret", "3+0")))
        #expect(healthy.contains(Check("unit.caret", "0+0")))
        #expect(healthy.contains(Check("code.caret", "2+0")))
        #expect(healthy.contains(Check("code.edited", "e\u{301}-e\u{301}")))
        #expect(healthy.contains(Check("note.caret", "8+0")))
        #expect(healthy.contains(Check("note.selection", "0+17")))
        #expect(
            healthy.contains(Check("label.receipt", "Label 1 seedx | A🌙x🌙A | 27B | e\u{301}-e\u{301} | ok")))
        let partial = Fault.shortLabelSelection
        #expect(expected(partial).checks.contains(Check("note.selection", "0+3")))
        #expect(expected(partial).checks.contains(Check("note.replaced", "ok\nab🌙!🌙cd\nend")))
    }

    @Test func checkingOnlyTheEstimateWouldMissAChangeInBindingTiming() throws {
        let healthy = expected(.estimateHealthy).checks
        #expect(healthy.count == 54)
        #expect(healthy.contains(Check("base.point.text", "2500.")))
        #expect(healthy.contains(Check("base.point.cents", "250000 | 1050")))
        #expect(healthy.contains(Check("base.committed", "2,500.90")))
        #expect(healthy.contains(Check("fee.complete.text", "12,75")))
        #expect(healthy.contains(Check("fee.complete.cents", "250090 | 1050")))
        #expect(healthy.contains(Check("estimate.receipt", "Estimate 1 | 250090 + 1275 = 251365")))
        for fault in [Fault.lateBase, .earlyFee, .missingGrouping, .staleTotal] {
            let changed = expected(fault).checks
            #expect(changed != healthy)
            #expect(changed.last == healthy.last)
        }
    }
}
extension EditingContractTests {
    @Test func normalizationInJustTheReceiptIsStillDataLoss() throws {
        let healthy = expected(.labelHealthy).checks
        let changed = expected(.normalizedLabelCode).checks
        #expect(healthy.dropLast() == changed.dropLast())
        let first = try #require(healthy.last)
        let second = try #require(changed.last)
        #expect(first.value == second.value)
        #expect(first != second)
        var local = simulated(.hidden)
        var external = simulated(.visible)
        let index = try #require(local.firstIndex { $0.fault == .normalizedLabelCode })
        local[index].checks = healthy
        external[index].checks = healthy
        #expect(throws: Discrepancy.self) { try compare(hidden: local, visible: external) }
    }

    @Test func refusingAPartialSelectionAndBypassingClickOverridesAreSeparateResults() throws {
        let local = simulated(.hidden)
        let external = simulated(.visible)
        let partial = try #require(local.firstIndex { $0.fault == .shortLabelSelection })
        #expect(local[partial].labelRoute == [Check("delivery", "rejected")])
        #expect(external[partial].labelRoute == [Check("delivery", "Command-A")])
        #expect(local[partial].checks == external[partial].checks)
        let index = try #require(local.firstIndex { $0.fault == .labelHealthy })
        let direct = try #require(local[index].labelRoute)
        let routed = try #require(external[index].labelRoute)
        #expect(direct.contains(Check("sender.insert", "seedxq")))
        #expect(routed.contains(Check("sender.insert", "q")))
        #expect(direct.last == Check("sender.result", "n"))
        #expect(routed.last == Check("sender.result", "qn"))
        for position in routed.indices {
            var altered = external
            altered[index].labelRoute?.remove(at: position)
            #expect(throws: Discrepancy.self) { try compare(hidden: local, visible: altered) }
        }
        var copied = external
        copied[index].windowMouseDowns = local[index].windowMouseDowns
        #expect(throws: Discrepancy.self) { try compare(hidden: local, visible: copied) }
    }
}
