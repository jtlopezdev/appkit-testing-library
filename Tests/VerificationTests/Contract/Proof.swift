struct UISummary: Decodable {
    let result: String
    let totalTestCount: Int
    let passedTests: Int
    let failedTests: Int
    let skippedTests: Int
    let expectedFailures: Int

    func check() throws {
        guard result == "Passed", totalTestCount == 1, passedTests == 1,
              failedTests == 0, skippedTests == 0, expectedFailures == 0 else {
            throw Discrepancy("A complete passing XCUITest run is required. Skips and expected failures are inconclusive.")
        }
    }
}

/// Compact evidence. The healthy trace plus each ordered prefix and its
/// differences can reconstruct every observation made by each driver.
struct Proof: Encodable {
    struct Scenario: Encodable {
        let fault: Fault
        let compared: Int
        let differences: [Check]
    }

    let observationsPerDriver: Int
    let healthy: [Check]
    let scenarios: [Scenario]

    init(hidden: [Run], visible: [Run]) throws {
        try compare(hidden: hidden, visible: visible)
        guard let baseline = hidden.first, baseline.fault == .healthy else {
            throw Discrepancy("Missing the healthy scenario.")
        }
        observationsPerDriver = hidden.reduce(0) { $0 + $1.checks.count }
        healthy = baseline.checks
        scenarios = try hidden.map { run in
            let pairs = zip(baseline.checks, run.checks)
            guard run.checks.count <= baseline.checks.count,
                  pairs.allSatisfy({ $0.key == $1.key }) else {
                throw Discrepancy("Unexpected step order for \(run.fault.rawValue).")
            }
            let differences = pairs.compactMap { $0 == $1 ? nil : $1 }
            guard run.fault == .healthy || !differences.isEmpty else {
                throw Discrepancy("The injected fault \(run.fault.rawValue) was undetected.")
            }
            return Scenario(fault: run.fault, compared: run.checks.count, differences: differences)
        }
    }
}
