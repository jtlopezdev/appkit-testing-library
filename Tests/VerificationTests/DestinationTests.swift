import Foundation
import Testing

/// Use the fields emitted by xcresulttool without recording device names or identifiers.
enum TestUIRecord {
    static let system = "macOS 27.2.1 (26B131)"
    static let architecture = "arm64"

    static var destination: [String: Any] {
        [
            "device": [
                "architecture": "arm64", "osVersion": "27.2.1", "osBuildNumber": "26B131",
                "platform": "macOS", "deviceName": "Private fixture name", "deviceId": "test identifier",
            ],
            "passedTests": 1, "failedTests": 0, "skippedTests": 0, "expectedFailures": 0,
        ]
    }

    static var result: [String: Any] {
        [
            "result": "Passed", "totalTestCount": 1, "passedTests": 1, "failedTests": 0,
            "skippedTests": 0, "expectedFailures": 0, "startTime": 1_597_271_947.935,
            "finishTime": 1_597_272_979.882, "devicesAndConfigurations": [destination],
        ]
    }
}

struct DestinationTests {
    private var result: [String: Any] { TestUIRecord.result }
    private var destination: [String: Any] { TestUIRecord.destination }

    @discardableResult
    private func validate(
        _ record: [String: Any], system: String = TestUIRecord.system,
        architecture: String = TestUIRecord.architecture
    ) throws -> Date {
        let data = try JSONSerialization.data(withJSONObject: record)
        let summary = try JSONDecoder().decode(UISummary.self, from: data)
        return try summary.checkedFinish(operatingSystem: system, architecture: architecture)
    }

    @Test func requireAgreementWithTheHostAndReuseTheOriginalCompletionTime() throws {
        let end = try validate(result)
        #expect(end == Date(timeIntervalSince1970: 1_597_272_979.882))
        #expect(try validate(result) == end)
        #expect(throws: Discrepancy.self) { try validate(result, system: "macOS 15.8.2 (24G77)") }
        #expect(throws: Discrepancy.self) { try validate(result, architecture: "x86_64") }
    }

    @Test func requireOneMacDestinationEvenWhenTheOverallResultPassed() throws {
        try validate(result)
        for value in [nil, [], [destination, destination]] as [[[String: Any]]?] {
            var changed = result
            changed["devicesAndConfigurations"] = value
            #expect(throws: (any Error).self) { try validate(changed) }
        }
        for key in ["passedTests", "failedTests", "skippedTests", "expectedFailures"] {
            var changed = result
            var config = destination
            config[key] = key == "passedTests" ? 0 : 1
            changed["devicesAndConfigurations"] = [config]
            #expect(throws: (any Error).self) { try validate(changed) }
        }
    }

    @Test func aPassingSummaryMayOmitTestFailuresOrSupplyAnEmptyArray() throws {
        let original = try validate(result)
        var changed = result
        changed["testFailures"] = []
        #expect(try validate(changed) == original)

        for invalid in [NSNull(), 0, "[]", [:], [NSNull()], [["message": "Private failure detail"]]] as [Any]
        {
            changed["testFailures"] = invalid
            #expect(throws: DecodingError.self) { try validate(changed) }
        }
    }

    @Test func aDifferentPlatformArchitectureOrBuildInvalidatesTheComparison() throws {
        for (key, other) in [
            ("osVersion", "15.8.2"), ("osBuildNumber", "26B130"),
            ("platform", "iOS"), ("architecture", "x86_64"),
        ] {
            for replacement in [nil, other] {
                var changed = result
                var config = destination
                var device = try #require(config["device"] as? [String: String])
                device[key] = replacement
                config["device"] = device
                changed["devicesAndConfigurations"] = [config]
                #expect(throws: (any Error).self) { try validate(changed) }
            }
        }
    }

    @Test func theUITestMustHaveAFinitePositiveDurationAndFinishInThePast() throws {
        for (key, value) in [
            ("startTime", nil), ("finishTime", nil), ("startTime", -2.0),
            ("finishTime", 1_597_271_947.935), ("finishTime", 1_597_271_946.935),
            ("finishTime", 1_597_272_979_882.0),
        ] as [(String, Double?)] {
            var changed = result
            changed[key] = value
            #expect(throws: (any Error).self) { try validate(changed) }
        }
    }
}
