import Testing

struct InventoryTests {
    @Test func scrollingAndSelectingHaveDifferentEffects() throws {
        let checks = expected(.inventoryHealthy).checks
        #expect(checks.count == 39)
        #expect(checks.contains(Check("end.selection", "0")))
        #expect(checks.contains(Check("end.viewport", "P116 P117 P118 P119 P120")))
        #expect(checks.contains(Check("end.visibleSelection", "none")))
        #expect(checks.contains(Check("home.viewport", "P100 P101 P102 P103 P104")))
        #expect(checks.contains(Check("typed.selection", "10")))
        #expect(checks.contains(Check("extended.selection", "10,11,12")))
        #expect(checks.contains(Check("contracted.selection", "10,11")))
        #expect(checks.contains(Check("ship.receipt", "Shipped 1 P110 P111")))
        #expect(checks.contains(Check("after.visibleSelection", "P110 Zephyr 4 | P111 Spare 4")))
    }

    @Test func aCorrectReceiptCannotProveTheTableUpdatedTheRightRows() throws {
        let fault = Fault.staleStock
        let changed = expected(fault).checks
        let baseline = expected(fault.workflow.baseline).checks
        let differences = zip(baseline, changed).filter { $0 != $1 }
        #expect(differences.map { $0.0.key } == ["after.visibleSelection"])
        #expect(changed.contains(Check("after.visibleSelection", "P110 Zephyr 5 | P111 Spare 5")))
    }
}
