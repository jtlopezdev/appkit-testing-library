import AppKit
import AppKitTesting
import Testing

@MainActor
struct RosterTests {
    @Test func dragSpacingCanSkipTheTuesdayPreview() async throws {
        let monitor = DesktopMonitor(audit: nil)
        defer { monitor.stop() }
        let expected = expectedRoster(.rosterHealthy)
        let extended = ProcessInfo.processInfo.environment["APPKIT_TESTING_STRESS"] == "1"
        let counts = extended ? Array(1...64) : [1, 2, 3, 4, 16]
        var missed: [Int] = []
        for steps in counts {
            await Task.yield()
            let run = try HiddenDriver().exerciseRoster(.rosterHealthy, monitor: monitor, steps: steps)
            try #require(run.checks.count == 29)
            let differences = zip(run.checks, expected.checks).compactMap { $0 == $1 ? nil : $0 }
            // Tuesday covers x = 248..<392 between the centers at 96 and
            // 544. Cross-multiply to check membership without rounding.
            let visitsTuesday = (1...steps).contains { index in
                (152 * steps..<296 * steps).contains(448 * index)
            }
            #expect(visitsTuesday == differences.isEmpty)
            if !differences.isEmpty {
                try #require(differences == [Check("add.visits", "Wed")])
                missed.append(steps)
            }
            #expect(
                run.checks.contains(Check("roster.receipt", "Published 1 Tue Bo | Wed Kim Ari | Thu Lee")))
            #expect(run.windowMouseDowns == "0" && run.mouseDowns == "0")
            try monitor.check()
        }
        print("MEASURE  \(counts.count) roster paths. Missed Tuesday at \(missed) drag steps.")
        #expect(missed == [1, 3])
    }

    @Test func aReleaseAtTheRightPlaceCannotHideAChangedDragOrAnExtraClick() throws {
        let hidden = simulated(.hidden)
        let visible = simulated(.visible)
        let index = try #require(hidden.firstIndex { $0.fault == .rosterHealthy })
        let healthy = hidden[index]
        try #require(healthy.checks.count == 29)
        let point = try #require(healthy.checks.firstIndex { $0.key == "add.input" })
        let input = try #require(healthy.checks[point].value)
        for edit in ["M1/0/8", "512.0", "Ari", "U1/0/8", "D1/0/8"] {
            var quiet = hidden
            var external = visible
            let altered = Check("add.input", input.replacingOccurrences(of: edit, with: "different"))
            quiet[index].checks[point] = altered
            external[index].checks[point] = altered
            #expect(throws: Discrepancy.self) { try compare(hidden: quiet, visible: external) }
        }
        var external = visible
        external[index].windowMouseDowns = "5"
        #expect(throws: Discrepancy.self) { try compare(hidden: hidden, visible: external) }

        let proof = try Proof(hidden: hidden, visible: visible)
        let scenarios = proof.scenarios.filter { $0.workflow == .roster }
        #expect(scenarios.count == 8 && scenarios.allSatisfy { $0.compared == 29 })
        let stale = try #require(scenarios.first { $0.fault == .staleShiftDisplay })
        #expect(stale.differences.map(\.key) == ["assign.roster", "roster.after"])
        let missed = try #require(scenarios.first { $0.fault == .missedShiftPreview })
        #expect(missed.differences == [Check("add.visits", "Wed")])
    }
}
