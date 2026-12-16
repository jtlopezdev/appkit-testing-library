/// Only the bundled matrix pins source revisions. The four-report check
/// can evaluate a new clean checkout on two measured configurations.
enum RecordedRevision: String, CaseIterable {
    case first = "32336a8a072022621f17b7bacc2054a7eeaa40f3"
    case second = "f70d386066e11f8c44c74c2c32d086a100c01e2d"
}

/// These profiles describe measured builds, not every minor release of an OS.
/// A new build needs independent measurements before it can use an exception.
enum RecordedRuntime: String, CaseIterable {
    case macOS15 = "macOS 15.8.3 (24H241)"
    case macOS26 = "macOS 26.7.3 (25G342)"
    case macOS27 = "macOS 27.0.1 (26A434)"

    init?(operatingSystem: String, architecture: String, xcode: String, swift: String) {
        guard let runtime = Self(rawValue: operatingSystem), architecture == "arm64" else { return nil }
        switch runtime {
        case .macOS15, .macOS26:
            guard xcode == "Xcode 26.3\nBuild version 17C529",
                swift == "Apple Swift version 6.2.4 (swiftlang-6.2.4.1.4 clang-1700.6.4.2)"
            else { return nil }
        case .macOS27:
            guard xcode == "Xcode 27.2\nBuild version 27B52",
                swift == "Apple Swift version 6.4.2 (swiftlang-6.4.2.1.9 clang-2100.4.1.1)"
            else { return nil }
        }
        self = runtime
    }

    var parentHittable: String { self == .macOS15 ? "true" : "false" }
    var externalBars: Int { self == .macOS27 ? 0 : 1 }

    var warnings: (source: WarningEvidence.Source, count: Int?) {
        switch self {
        case .macOS15: (.unavailable, nil)
        case .macOS26: (.testResults, 1)
        case .macOS27: (.summary, 1)
        }
    }
}

/// Only verified schema 4 recordings can enter the compatibility comparison.
/// A behavioral match never certifies strict repeatability or toolchain parity.
struct CompatibilitySample {
    private let report: Report
    private let runtime: RecordedRuntime
    private let componentAudit: ArchiveAudit

    init(_ report: Report, hidden: [Run]) throws {
        guard
            let runtime = RecordedRuntime(
                operatingSystem: report.operatingSystem, architecture: report.architecture,
                xcode: report.xcode, swift: report.swift)
        else { throw Discrepancy("No compatibility contract for this OS, architecture and toolchain.") }
        try report.replayCurrent(hidden: hidden)
        guard report.warningSource == runtime.warnings.source,
            report.runtimeWarningCount == runtime.warnings.count
        else { throw Discrepancy("Unexpected runtime warning evidence on \(runtime.rawValue).") }
        guard let audit = report.audit, audit.blank.count == runtime.externalBars else {
            throw Discrepancy("Unexpected blank-window Touch Bar audit on \(runtime.rawValue).")
        }
        self.report = report
        self.runtime = runtime
        componentAudit = try audit.applicationFindings()
    }

    struct Result: CustomStringConvertible {
        fileprivate let first: Report
        fileprivate let second: Report

        var revision: String { first.revision }
        var observations: Int { first.proof.observationsPerDriver }
        var matchingTools: Bool { first.xcode == second.xcode && first.swift == second.swift }
        var warningCountsAvailable: Bool {
            first.runtimeWarningCount != nil && second.runtimeWarningCount != nil
        }

        var description: String {
            func readings(_ report: Report) -> String {
                let parent = report.proof.nativeControls.visible.first?.value ?? "unavailable"
                let bars = report.audit.map { String($0.blank.count) } ?? "unavailable"
                let source = report.warningSource?.rawValue ?? "unavailable"
                let warnings = report.runtimeWarningCount.map { "\($0) (\(source))" } ?? "unavailable"
                return "\(report.operatingSystem) stepper.hittable=\(parent), "
                    + "external Touch Bars=\(bars), warnings=\(warnings)"
            }
            return
                "COMPATIBILITY  \(revision.prefix(7)) matched \(observations) observations and shared probes "
                + "with \(matchingTools ? "matching" : "different") tools. "
                + "\(readings(first)) / \(readings(second)). Strict parity remains separate."
        }
    }

    static func compare(_ samples: [Self]) throws -> Result {
        guard samples.count == 4 else { throw Discrepancy("Compatibility requires two pairs of reports.") }
        let a = samples[0]
        let b = samples[2]
        guard a.runtime != b.runtime, a.report.revision == b.report.revision else {
            throw Discrepancy("Compatibility requires two different macOS versions at one revision.")
        }
        for i in [0, 2] {
            let first = samples[i]
            let next = samples[i + 1]
            guard first.runtime == next.runtime, first.report.revision == next.report.revision,
                first.report.date < next.report.date
            else {
                throw Discrepancy("Supply a chronological pair at one revision for each measured runtime.")
            }
            // Compare the unmodified records within a pair, including all platform readings.
            guard first.report.proof == next.report.proof, first.report.audit == next.report.audit else {
                throw Discrepancy("A repeated proof or audit changed on \(first.runtime.rawValue).")
            }
        }
        guard a.report.proof.sharedBehavior == b.report.proof.sharedBehavior else {
            throw Discrepancy("An ordered observation, routing probe or unsupported-action boundary changed.")
        }
        guard a.componentAudit == b.componentAudit else {
            throw Discrepancy("The application accessibility findings changed across systems.")
        }
        return Result(first: a.report, second: b.report)
    }

    /// Keep historical revisions separate. Require the full set of measured
    /// runtimes in each one so a duplicate cannot stand in for a missing pair.
    static func matrix(_ samples: [Self]) throws -> [Result] {
        let revisions = Dictionary(grouping: samples, by: { $0.report.revision })
        guard revisions.keys.sorted() == RecordedRevision.allCases.map(\.rawValue).sorted() else {
            throw Discrepancy("Expected the two original Git revisions in the recording matrix.")
        }
        var results: [Result] = []
        for (revision, recordings) in revisions.sorted(by: { $0.key < $1.key }) {
            let groups = Dictionary(grouping: recordings, by: { $0.runtime })
            let pairs = try RecordedRuntime.allCases.map { runtime in
                guard let pair = groups[runtime], pair.count == 2 else {
                    throw Discrepancy("Expected two recordings of \(runtime.rawValue) at \(revision).")
                }
                return pair
            }
            for (i, first) in pairs.enumerated() {
                for second in pairs.dropFirst(i + 1) {
                    results.append(try compare(first + second))
                }
            }
        }
        return results
    }
}

extension ArchiveAudit {
    /// replayCurrent has already checked the external bar against the blank
    /// window, the anonymous control and every reading. Preserve the ordered
    /// application controls and all their properties except the count of that bar.
    fileprivate func applicationFindings() throws -> Self {
        func controls(_ issues: [AuditObservation]) throws -> [AuditObservation] {
            guard issues.suffix(blank.count).elementsEqual(blank) else {
                throw Discrepancy("Unexpected order of the external Touch Bar finding.")
            }
            return try issues.dropLast(blank.count).map { issue in
                guard issue.kind == .button, issue.applicationBars == blank.count else {
                    throw Discrepancy("Unexpected application control or Touch Bar count.")
                }
                var control = issue
                control.applicationBars = 0
                return control
            }
        }
        var result = self
        result.blank = []
        result.anonymous = try controls(anonymous)
        for i in readings.indices {
            result.readings[i].issues = try controls(readings[i].issues)
        }
        return result
    }
}
