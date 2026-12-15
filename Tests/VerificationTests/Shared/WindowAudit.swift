/// Only the reference driver's description audit uses these values.
struct AuditObservation: Codable, Equatable, Sendable {
    enum Kind: String, Codable { case touchBar, button, unknown }

    var kind: Kind
    var identifier: String
    var emptyLabel: Bool
    var hit: Bool
    var descendants: Int
    var applicationBars: Int
    var windowBars: Int
}

struct WindowAudit {
    struct Mismatch: Error {}
    let observations: [AuditObservation]

    init(_ observations: [AuditObservation]) {
        self.observations = observations
    }

    /// Require the identical supplementary finding on a blank window in
    /// the same XCUITest. Never discard an application control or a duplicate.
    func buttons(comparedWith plain: [AuditObservation]) throws -> String {
        let emptyBar = AuditObservation(
            kind: .touchBar, identifier: "", emptyLabel: true, hit: true,
            descendants: 0, applicationBars: 1, windowBars: 0)
        guard plain.isEmpty || plain == [emptyBar] else { throw Mismatch() }
        var extras: [AuditObservation] = []
        var identifiers: [String] = []
        for issue in observations {
            switch issue.kind {
            case .touchBar: extras.append(issue)
            case .button:
                guard !issue.identifier.isEmpty, issue.emptyLabel else { throw Mismatch() }
                identifiers.append(issue.identifier)
            case .unknown: throw Mismatch()
            }
        }
        guard extras == plain else { throw Mismatch() }
        return identifiers.sorted().joined(separator: ",")
    }
}

struct VisibleExport: Codable {
    let runs: [Run]
    let audit: ArchiveAudit
}

/// Retain both controls and every finding in the external recording. Only
/// the verifier knows which application buttons should be reported.
struct ArchiveAudit: Codable, Equatable, Sendable {
    struct Reading: Codable, Equatable, Sendable {
        let fault: Fault
        var issues: [AuditObservation]
    }

    var blank: [AuditObservation]
    var anonymous: [AuditObservation]
    var readings: [Reading] = []

    init(blank: [AuditObservation], anonymous: [AuditObservation]) {
        self.blank = blank
        self.anonymous = Self.ordered(anonymous)
    }

    private static func ordered(_ issues: [AuditObservation]) -> [AuditObservation] {
        issues.sorted { $0.kind.rawValue < $1.kind.rawValue }
    }

    mutating func record(_ fault: Fault, _ issues: [AuditObservation]) {
        readings.append(Reading(fault: fault, issues: Self.ordered(issues)))
    }

    func checkControls() throws {
        _ = try WindowAudit(blank).buttons(comparedWith: blank)
        let button = AuditObservation(
            kind: .button, identifier: "", emptyLabel: true, hit: true, descendants: 0,
            applicationBars: blank.count, windowBars: 0)
        guard anonymous == [button] + blank else { throw WindowAudit.Mismatch() }
    }
}
