/// An explicit summary list can establish zero. The secondary reader
/// requires matching, positive per-test evidence in three XCResult views.
struct WarningEvidence {
    enum Source: String, Codable {
        case summary, testResults, unavailable
    }

    let source: Source
    let count: Int?

    init(summaryCount: Int?, corroborated: String, xcode: String) throws {
        if let summaryCount {
            guard summaryCount >= 0,
                corroborated.isEmpty || String(summaryCount) == corroborated
            else { throw Discrepancy("Conflicting Xcode warning counts.") }
            count = summaryCount
            source = .summary
        } else if corroborated.isEmpty {
            count = nil
            source = .unavailable
        } else {
            guard let n = Int(corroborated), n > 0, String(n) == corroborated,
                xcode == "Xcode 26.3\nBuild version 17C529"
            else { throw Discrepancy("Unverified secondary warning count.") }
            count = n
            source = .testResults
        }
    }
}
