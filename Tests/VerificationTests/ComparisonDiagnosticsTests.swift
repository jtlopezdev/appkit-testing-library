import Foundation
import Testing

struct ComparisonDiagnosticsTests {
    @Test func bothSyntheticDriversAndTheRecordedVisibleRunHaveNoDifferences() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let file = root.appendingPathComponent("Verification/Evidence/Previous/macos-27.2.1-xcode-27.2.json")
        let recorded = try decoder.decode(Report.self, from: Data(contentsOf: file)).proof.visibleRuns()
        let counts = faultCounts(hidden: simulated(.hidden), visible: recorded)
        #expect(counts.map(\.workflow) == Workflow.allCases)
        #expect(counts.reduce(0) { $0 + $1.both } == 121)
        #expect(counts.allSatisfy { $0.visibleOnly + $0.hiddenOnly + $0.neither + $0.unassessed == 0 })
        for lane in [Lane.hidden, .visible] {
            let lines = comparisonDiagnostics(simulated(lane), lane: lane)
            #expect(
                lines == [
                    "DIAGNOSTIC  \(lane) main=0 scenarios=0 malformed=0 native=0 indistinguishable=0 unassessed=0"
                ])
            if lane == .visible { #expect(comparisonDiagnostics(recorded, lane: lane) == lines) }
        }
    }

    @Test func calibratedRecordingsRepeatTheCompleteEarlierProof() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        func read(_ name: String) throws -> Report {
            let file = root.appendingPathComponent("Verification/Evidence/\(name).json")
            return try decoder.decode(Report.self, from: Data(contentsOf: file))
        }
        let first = try read("macos-27.0.1-xcode-27.2-a")
        let second = try read("macos-27.0.1-xcode-27.2-b")
        try second.requireRepeat(of: first)
        let previous = try read("Previous/macos-27.2.1-xcode-27.2")
        let rowA = try read("Previous/macos-27.0.1-xcode-27.2-a")
        let rowB = try read("Previous/macos-27.0.1-xcode-27.2-b")
        try rowB.requireRepeat(of: rowA)
        #expect(rowA.proof == previous.proof)
        #expect(first.proof == rowA.proof)
        #expect(first.schema == 4)
        #expect(first.audit?.readings.count == 16)
        #expect(first.audit?.blank == [])
        #expect(first.warningSource == .summary)
        #expect(second.warningSource == .summary)
        #expect(first.runtimeWarningCount == 1 && second.runtimeWarningCount == 1)
    }

    @Test func listsEveryDifferentStepAndComparesTheActualHealthyPrefix() throws {
        var runs = simulated(.visible)
        let schedule = try #require(runs.firstIndex { $0.fault == .scheduleHealthy })
        let broken = try #require(runs.firstIndex { $0.fault == .savedOldRoster })
        runs[0].checks[0] = Check("ready", "private")
        runs[0].checks[1] = Check("task.count", nil)
        runs[schedule].nativeControls?[0] = Check("stepper.hittable", "private")
        runs[schedule].nativeControls?[1] = Check("up.hittable", nil)
        runs[broken].checks = expected(.rosterHealthy).checks
        #expect(throws: Discrepancy.self) { try validate(runs, lane: .visible) }
        let lines = comparisonDiagnostics(runs, lane: .visible)
        #expect(lines.contains("DIAGNOSTIC  visible healthy main ready,task.count"))
        #expect(lines.contains("DIAGNOSTIC  visible scheduleHealthy native stepper.hittable,up.hittable"))
        #expect(lines.contains("DIAGNOSTIC  visible savedOldRoster main roster.receipt"))
        #expect(lines.contains("DIAGNOSTIC  visible indistinguishable savedOldRoster"))
        #expect(
            lines.last
                == "DIAGNOSTIC  visible main=3 scenarios=2 malformed=0 native=2 indistinguishable=1 unassessed=0"
        )
        #expect(!lines.joined().contains("private"))
        let healthy = try #require(runs.firstIndex { $0.fault == .rosterHealthy })
        runs[healthy].checks[0] = Check("ari.count", nil)
        #expect(comparisonDiagnostics(runs, lane: .visible).last?.contains("indistinguishable=0") == true)
    }

    @Test func aSingleFailureCanHaveIndependentPositionAndOutcomeDifferences() throws {
        var runs = simulated(.visible)
        for i in runs.indices {
            if runs[i].fault == .missedCenter {
                runs[i].checks = expected(.healthy).checks
            }
            if runs[i].fault.workflow == .roster {
                for j in runs[i].checks.indices {
                    let reading = runs[i].checks[j]
                    guard ["add.input", "locked.input", "assign.input"].contains(reading.key) else {
                        continue
                    }
                    let trace = try #require(reading.value)
                    let moved = trace.replacingOccurrences(of: "@512.0,32.0", with: "@512.0,33.0")
                        .replacingOccurrences(of: "@288.0,32.0", with: "@288.0,33.0")
                        .replacingOccurrences(of: "@288.0,-96.0", with: "@288.0,-95.0")
                    runs[i].checks[j] = Check(reading.key, moved)
                }
            }
            if runs[i].fault == .scheduleHealthy {
                runs[i].nativeControls?[0] = Check("stepper.hittable", "true")
            }
        }
        #expect(throws: Discrepancy.self) { try Proof(hidden: simulated(.hidden), visible: runs) }
        let lines = comparisonDiagnostics(runs, lane: .visible)
        #expect(lines.contains("DIAGNOSTIC  visible missedCenter main pin.after,pin.action,feedback"))
        #expect(lines.contains("DIAGNOSTIC  visible indistinguishable missedCenter"))
        #expect(lines.filter { $0.hasSuffix("main add.input,locked.input,assign.input") }.count == 8)
        #expect(lines.contains("DIAGNOSTIC  visible scheduleHealthy native stepper.hittable"))
        #expect(
            lines.last
                == "DIAGNOSTIC  visible main=27 scenarios=9 malformed=0 native=1 indistinguishable=1 unassessed=0"
        )
    }

    @Test func missingRepeatedAndReorderedChecksCannotHideBehindValues() {
        var runs = simulated(.hidden)
        runs[1].checks.removeLast()
        runs[2].checks.swapAt(0, 1)
        runs[3].checks.insert(runs[3].checks[0], at: 0)
        runs[4].checks[0] = Check("untrusted\nkey", "private")
        let lines = comparisonDiagnostics(runs, lane: .hidden)
        #expect(lines.last?.contains("scenarios=4 malformed=4") == true)
        #expect(lines.last?.contains("indistinguishable=0 unassessed=4") == true)
        #expect(!lines.joined().contains("untrusted"))
        #expect(!lines.joined().contains("private"))
        #expect(lines.allSatisfy { !$0.contains("\n") })
    }

    @Test func incompleteRepeatedOrReorderedScenariosAreExplicit() {
        let runs = simulated(.visible)
        var shuffled = runs
        shuffled.swapAt(0, 1)
        for altered in [Array(runs.dropFirst()), runs + [runs[0]], shuffled, []] {
            let lines = comparisonDiagnostics(altered, lane: .visible)
            #expect(lines.first?.hasPrefix("DIAGNOSTIC  visible invalid scenario order") == true)
            #expect(lines.last?.contains("indistinguishable=0") == true)
        }
    }
}

extension ComparisonDiagnosticsTests {
    @Test func pairedCountsSeparateMissesFromIncompleteOrUnexpectedEvidence() throws {
        var hidden = simulated(.hidden)
        var visible = simulated(.visible)
        let healthy = expected(.healthy).checks
        func miss(_ fault: Fault, in runs: inout [Run]) throws {
            let index = try #require(runs.firstIndex { $0.fault == fault })
            runs[index].checks = Array(healthy.prefix(runs[index].checks.count))
        }
        try miss(.duplicate, in: &hidden)
        try miss(.wrongRole, in: &visible)
        try miss(.disabled, in: &hidden)
        try miss(.disabled, in: &visible)
        hidden.removeAll { $0.fault == .resetToggle }
        visible.append(expected(.renamed))
        let wrong = try #require(hidden.firstIndex { $0.fault == .wrongFocus })
        hidden[wrong].checks[0] = Check("ready", "private")
        let malformed = try #require(visible.firstIndex { $0.fault == .ignoredSubmit })
        visible[malformed].checks.removeFirst()
        let form = try #require(faultCounts(hidden: hidden, visible: visible).first)
        #expect(form.workflow == .form)
        #expect(form.both == 4)
        #expect(form.visibleOnly == 1)
        #expect(form.hiddenOnly == 1)
        #expect(form.neither == 1)
        #expect(form.unassessed == 4)
        #expect(!form.description.contains("private"))
        // An invalid healthy control cannot establish a catch or a miss.
        hidden[0].checks[0] = Check("ready", nil)
        #expect(faultCounts(hidden: hidden, visible: visible).first?.unassessed == 11)
        #expect(throws: Discrepancy.self) { try validate(visible, lane: .visible) }
    }
}
