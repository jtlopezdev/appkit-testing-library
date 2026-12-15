import Foundation
import Testing

/// These are assertions about specific saved recordings. The independent
/// contract and strict release checks still apply to every new collection.
struct RecordedRuntimeTests {
    private func pair(_ name: String) throws -> (Report, Report) {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        func read(_ suffix: String) throws -> Report {
            let file = root.appendingPathComponent("Verification/Evidence/\(name)-\(suffix).json")
            let report = try decoder.decode(Report.self, from: Data(contentsOf: file))
            try report.requireProvenance()
            try #require(report.schema == 4 && report.architecture == "arm64")
            try #require(report.revision == "32336a8a072022621f17b7bacc2054a7eeaa40f3")
            return report
        }
        let a = try read("a")
        let b = try read("b")
        try #require(a.date < b.date)
        try #require(a.operatingSystem == b.operatingSystem && a.xcode == b.xcode && a.swift == b.swift)
        try #require(a.audit == b.audit && a.proof == b.proof)
        return (a, b)
    }

    @Test func repeatedProofsCanStillHaveDifferentAuditControlsAndTools() throws {
        let (a, b) = try pair("macos-26.7.3-xcode-26.3")
        let (c, d) = try pair("macos-27.0.1-xcode-27.2")
        try b.requireRepeat(of: a)
        try d.requireRepeat(of: c)
        #expect(a.proof == c.proof)
        #expect(a.audit?.blank.count == 1)
        #expect(c.audit?.blank.count == 0)
        #expect(a.swift != c.swift && a.xcode != c.xcode)
        for report in [a, b] {
            #expect(report.warningSource == .testResults && report.runtimeWarningCount == 1)
        }
        #expect(throws: Discrepancy.self) { try Report.requireDifferentRuntimes([a, b, c, d]) }
    }

    @Test func matchingToolsPreserveTheSingleStepperDifferenceAndMissingCounts() throws {
        let (a, b) = try pair("macos-15.8.3-xcode-26.3")
        let (c, d) = try pair("macos-26.7.3-xcode-26.3")
        try d.requireRepeat(of: c)
        #expect(a.swift == c.swift && a.xcode == c.xcode)
        #expect(a.audit == c.audit)
        let left = a.proof
        let right = c.proof
        #expect(left.baselines == right.baselines)
        #expect(left.scenarios == right.scenarios)
        #expect(left.observationsPerDriver == 5165 && right.observationsPerDriver == 5165)
        #expect(left.menuRoutingFault == right.menuRoutingFault)
        #expect(left.windowRoutingFault == right.windowRoutingFault)
        #expect(left.pointerOnlyFault == right.pointerOnlyFault)
        #expect(left.nativeControls.hidden == right.nativeControls.hidden)
        #expect(left.nativeControls.visible.first == Check("stepper.hittable", "true"))
        #expect(right.nativeControls.visible.first == Check("stepper.hittable", "false"))
        #expect(left.nativeControls.visible.dropFirst() == right.nativeControls.visible.dropFirst())
        for report in [a, b] {
            #expect(report.warningSource == .unavailable && report.runtimeWarningCount == nil)
        }
        #expect(throws: Discrepancy.self) { try b.requireRepeat(of: a) }
        #expect(throws: Discrepancy.self) { try Report.requireDifferentRuntimes([a, b, c, d]) }
    }
}
