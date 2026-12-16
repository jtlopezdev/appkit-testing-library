import Foundation

struct UISummary: Decodable {
    // Decode only the facts used here. Names, identifiers, diagnostic
    // messages and paths in the original result stay out of the report.
    struct Warning: Decodable {
        let issueType: String
    }

    struct Configuration: Decodable {
        struct Device: Decodable {
            let platform, architecture, osVersion, osBuildNumber: String
        }

        let device: Device
        let passedTests, failedTests, skippedTests, expectedFailures: Int
    }

    let result: String
    let totalTestCount, passedTests, failedTests, skippedTests, expectedFailures: Int
    let runtimeWarnings: [Warning]?
    let devicesAndConfigurations: [Configuration]
    let startTime, finishTime: TimeInterval

    private enum CodingKeys: String, CodingKey {
        case result, totalTestCount, passedTests, failedTests, skippedTests, expectedFailures
        case runtimeWarnings, devicesAndConfigurations, startTime, finishTime, testFailures
    }

    init(from decoder: any Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        // Older summaries can omit this list. Never decode individual failure records.
        if fields.contains(.testFailures) {
            guard let failures = try? fields.nestedUnkeyedContainer(forKey: .testFailures), failures.isAtEnd
            else {
                throw DecodingError.dataCorruptedError(
                    forKey: .testFailures, in: fields,
                    debugDescription: "Expected an empty test failure list.")
            }
        }
        result = try fields.decode(String.self, forKey: .result)
        totalTestCount = try fields.decode(Int.self, forKey: .totalTestCount)
        passedTests = try fields.decode(Int.self, forKey: .passedTests)
        failedTests = try fields.decode(Int.self, forKey: .failedTests)
        skippedTests = try fields.decode(Int.self, forKey: .skippedTests)
        expectedFailures = try fields.decode(Int.self, forKey: .expectedFailures)
        runtimeWarnings = try fields.decodeIfPresent([Warning].self, forKey: .runtimeWarnings)
        devicesAndConfigurations = try fields.decode([Configuration].self, forKey: .devicesAndConfigurations)
        startTime = try fields.decode(TimeInterval.self, forKey: .startTime)
        finishTime = try fields.decode(TimeInterval.self, forKey: .finishTime)
    }

    /// Validate the actual XCUITest destination and date the run by its
    /// completion. Converting the same result again must keep the same date.
    func checkedFinish(operatingSystem: String, architecture: String) throws -> Date {
        guard result == "Passed", totalTestCount == 1, passedTests == 1,
            failedTests == 0, skippedTests == 0, expectedFailures == 0
        else {
            throw Discrepancy(
                "A complete passing XCUITest run is required. Skips and expected failures are inconclusive.")
        }
        if let runtimeWarnings, runtimeWarnings.contains(where: { $0.issueType != "Runtime Warning" }) {
            throw Discrepancy("Unexpected issue in the runtime warning list.")
        }
        guard devicesAndConfigurations.count == 1, let run = devicesAndConfigurations.first,
            run.passedTests == 1, run.failedTests == 0, run.skippedTests == 0, run.expectedFailures == 0
        else {
            throw Discrepancy("Expected exactly one passing UI test on one destination.")
        }
        let device = run.device
        guard device.platform == "macOS", !device.osVersion.isEmpty, !device.osBuildNumber.isEmpty,
            operatingSystem == "macOS \(device.osVersion) (\(device.osBuildNumber))",
            !architecture.isEmpty, architecture == device.architecture
        else {
            throw Discrepancy(
                "Xcode's test destination differs from the runner's macOS version, build or architecture.")
        }
        guard startTime > 0, finishTime > startTime, finishTime <= Date().timeIntervalSince1970 else {
            throw Discrepancy("Expected a completed UI test interval in seconds since 1970.")
        }
        return Date(timeIntervalSince1970: finishTime)
    }
}
