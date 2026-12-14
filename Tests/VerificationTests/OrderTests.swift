import Testing

struct OrderTests {
    @Test func aVetoMustBeVisibleBeforeTheCorrectionAndAnOrderMustUseTheCommittedQuantity() {
        let checks = expected(.orderHealthy).checks
        #expect(checks.contains(Check("rejected.validation", "Enter a positive quantity")))
        #expect(checks.contains(Check("rejected.commit", "No quantity")))
        #expect(checks.contains(Check("corrected.quantity", "12")))
        #expect(checks.contains(Check("tab.commit", "Committed 1 | 12")))
        #expect(checks.contains(Check("typed.reference", "ok")))
        #expect(checks.contains(Check("typed.review", "Not reviewed")))
        #expect(checks.contains(Check("return.review", "Review 1 | 12 | ok")))
        #expect(checks.contains(Check("confirm.result", "Confirmed 1 | 12 | ok")))
        #expect(checks.contains(Check("append.after", "seedx")))
    }

    @Test func agreementOnAnUncommittedOrderOrMissingRejectionFails() throws {
        let local = simulated(.hidden)
        let remote = simulated(.visible)
        let index = try #require(local.firstIndex { $0.fault == .orderHealthy })
        for change in [
            Check("rejected.validation", "Ready"), Check("tab.commit", "No quantity"),
            Check("typed.review", "Review 1 | 12 | ok"), Check("confirm.result", "Confirmed 1 | 12 | draft"),
        ] {
            var hidden = local
            var visible = remote
            let position = try #require(local[index].checks.firstIndex { $0.key == change.key })
            hidden[index].checks[position] = change
            visible[index].checks[position] = change
            #expect(throws: Discrepancy.self) { try compare(hidden: hidden, visible: visible) }
        }
    }

    @Test func thePrefilledFieldMustKeepBothInputRoutesAndResults() throws {
        let hidden = simulated(.hidden)
        let visible = simulated(.visible)
        let index = try #require(hidden.firstIndex { $0.fault == .orderHealthy })
        let probe = try #require(visible[index].prefilledField)
        for bad: [Check]? in [
            nil, [], hidden[index].prefilledField, [probe[0], Check("after", "x"), probe[2]],
            [probe[0], probe[1], Check("mouseDowns", "0")],
        ] {
            var changed = visible
            changed[index].prefilledField = bad
            #expect(throws: Discrepancy.self) { try compare(hidden: hidden, visible: changed) }
        }
        var swapped = hidden
        swapped[index].prefilledField = probe
        #expect(throws: Discrepancy.self) { try compare(hidden: swapped, visible: visible) }
    }

    @Test @MainActor func correctionsFollowTheActualFieldEditor() throws {
        let monitor = DesktopMonitor()
        defer { monitor.stop() }
        for fault in Fault.allCases where fault.workflow == .order {
            let run = try HiddenDriver().exerciseOrder(fault, monitor: monitor)
            let contract = expected(fault)
            #expect(run.checks.count == contract.checks.count)
            for (actual, wanted) in zip(run.checks, contract.checks) {
                #expect(actual == wanted, "\(fault)")
            }
            #expect(run.mouseDowns == "0")
            #expect(run.prefilledField == (fault == .orderHealthy ? expectedPrefilledField(.hidden) : nil))
            try monitor.check()
        }
    }

    @Test @MainActor func aCenterCaretAppendsLikeTheExternalClickWithoutAMouseDown() throws {
        let monitor = DesktopMonitor()
        defer { monitor.stop() }
        let order = try HiddenDriver().exerciseOrder(.orderHealthy, monitor: monitor, noteInput: .centerCaret)
        #expect(order.checks == expected(.orderHealthy).checks)
        #expect(order.mouseDowns == "0")
        #expect(
            order.prefilledField == [
                Check("before", "seed"), Check("after", "seedx"), Check("mouseDowns", "0"),
            ])
        try monitor.check()
    }

    @Test func theCenterProbeCannotReuseEitherExistingRouteOrSkipTheOrder() throws {
        let hidden = simulated(.hidden)
        let visible = simulated(.visible)
        let proof = try Proof(hidden: hidden, visible: visible)
        let index = try #require(hidden.firstIndex { $0.fault == .orderHealthy })
        var center = hidden[index]
        center.prefilledField = [
            Check("before", "seed"), Check("after", "seedx"), Check("mouseDowns", "0"),
        ]
        try proof.verifyCenterOrder(center)
        for wrong in [hidden[index], visible[index]] {
            #expect(throws: Discrepancy.self) { try proof.verifyCenterOrder(wrong) }
        }
        for position in center.checks.indices {
            var incomplete = center
            incomplete.checks.remove(at: position)
            #expect(throws: Discrepancy.self) { try proof.verifyCenterOrder(incomplete) }
        }
        for missing in 0..<3 {
            var incomplete = center
            incomplete.prefilledField?.remove(at: missing)
            #expect(throws: Discrepancy.self) { try proof.verifyCenterOrder(incomplete) }
        }
    }
}
