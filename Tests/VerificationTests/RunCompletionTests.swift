import Foundation
import Testing

struct RunCompletionTests {
    private let first = "One.A/first()"
    private let second = "Two.B/second()"
    private var list: String { first + "\n" + second + "\n" }

    private func event(
        _ kind: String, _ name: String? = nil, symbol: String = "pass", text: String = "Passed."
    ) -> String {
        let id = name.map { #","testID":"\#($0)/File.swift:4:2""# } ?? ""
        let status =
            ["testEnded", "runEnded"].contains(kind)
            ? #","messages":[{"symbol":"\#(symbol)","text":"\#(text)"}]"# : ""
        return #"{"kind":"event","payload":{"kind":"\#(kind)"\#(id)\#(status)}}"#
    }

    private func parameterized(_ name: String, count: Int) -> [String] {
        var rows = run(name)
        rows[0] = rows[0].replacingOccurrences(
            of: #""kind":"function""#, with: #""kind":"function","isParameterized":true"#)
        rows[3] = event(
            "testEnded", name,
            text: "Test \(name) with \(count) test case\(count == 1 ? "" : "s") passed after 0.023 seconds.")
        return rows
    }

    private func run(_ name: String) -> [String] {
        [
            #"{"kind":"test","payload":{"kind":"function","id":"\#(name)/File.swift:4:2"}}"#,
            event("runStarted"), event("testStarted", name), event("testEnded", name), event("runEnded"),
        ]
    }

    private func verify(
        _ records: [String], discovery: String? = nil, console: String = "", filter: String = "",
        buildDescription: Data? = nil
    ) throws -> Int {
        try RunCompletion.verify(
            discovery: discovery ?? list, events: records.joined(separator: "\n"), console: console,
            filter: filter, buildDescription: buildDescription)
    }

    private func capture(_ script: String) throws -> (Int32, Data, Data, Data) {
        let runner = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Verification/capture-test.sh")
        let files = FileManager.default
        let root = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try files.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? files.removeItem(at: root) }

        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/bash")
        task.arguments = [runner.path, root.path, "/bin/bash", "-c", script]
        let output = Pipe()
        let errors = Pipe()
        task.standardOutput = output
        task.standardError = errors
        try task.run()
        task.waitUntilExit()
        return (
            task.terminationStatus, try Data(contentsOf: root.appendingPathComponent("console.log")),
            output.fileHandleForReading.readDataToEndOfFile(),
            errors.fileHandleForReading.readDataToEndOfFile()
        )
    }

    @Test func aBuildWarningMustNotSplitAUnicodeTestResult() throws {
        // SwiftPM wrote its warning between the second and third bytes of ✔.
        let (code, log, output, errors) = try capture(
            #"printf '\342\234'; printf 'warning: build\n' >&2; printf '\224 pass\n'"#)
        #expect(code == 0)
        #expect(output == Data("✔ pass\n".utf8))
        #expect(errors == Data("warning: build\n".utf8))
        #expect(String(data: log, encoding: .utf8) == "✔ pass\n\nwarning: build\n")
    }

    @Test func keepSanitizerDiagnosticsIntactWhenAResultArrivesBetweenWrites() throws {
        let (code, log, _, _) = try capture(
            #"printf 'WARNING: Thread' >&2; printf 'ok'; printf 'Sanitizer: race' >&2"#)
        #expect(code == 0)
        let console = try #require(String(data: log, encoding: .utf8))
        #expect(throws: (any Error).self) {
            try verify(run(first) + run(second), console: console)
        }
    }

    @Test func preserveFailureStatusAndInvalidBytes() throws {
        let (code, log, _, _) = try capture(#"printf 'fail\n'; printf '\377' >&2; exit 7"#)
        #expect(code == 7)
        #expect(log == Data("fail\n\n".utf8) + Data([255]))
        #expect(String(data: log, encoding: .utf8) == nil)
    }

    @Test func unicodeLineSeparatorsInTestArgumentsBelongToOneJSONRecord() throws {
        for separator in ["\u{85}", "\u{2028}", "\u{2029}"] {
            var rows = run(first) + run(second)
            rows[3] = event("testEnded", first, text: "A\(separator)B")
            #expect(try verify(rows) == 2)
        }
    }

    @Test func requireLineFeedsBetweenRecordsInAllThreeInputs() throws {
        let rows = run(first) + run(second)
        let console = [opened, started, passed, suite]
        for ending in ["\n", "\r\n"] {
            #expect(
                try verify(
                    [rows.joined(separator: ending)], discovery: [first, second].joined(separator: ending))
                    == 2)
            #expect(
                try verify(run(first), discovery: discovered, console: console.joined(separator: ending)) == 2
            )
        }
        for separator in ["\u{85}", "\u{2028}", "\u{2029}"] {
            #expect(throws: (any Error).self) { try verify([rows.joined(separator: separator)]) }
            #expect(throws: (any Error).self) { try verify(rows, discovery: first + separator + second) }
            #expect(throws: (any Error).self) {
                try verify(run(first), discovery: discovered, console: console.joined(separator: separator))
            }
        }
    }

    @Test func aSuccessfulFirstTargetDoesNotCoverAPartialOrMissingSecondTarget() throws {
        let a = run(first)
        let b = run(second)
        #expect(try verify(a + b) == 2)
        for length in 0..<b.count {
            #expect(throws: (any Error).self) { try verify(a + b.prefix(length)) }
        }
        #expect(throws: (any Error).self) { try verify(a + b + ["{"]) }
    }

    @Test func aBalancedRunCanStillMissOrRepeatATest() throws {
        let all = run(first) + run(second)
        #expect(throws: (any Error).self) { try verify(all + run(second)) }
        #expect(throws: (any Error).self) { try verify(all, discovery: first) }
        #expect(throws: (any Error).self) { try verify(all, discovery: list + first) }
        #expect(throws: (any Error).self) { try verify(Array(all.prefix(7)) + [event("runEnded")]) }
        var outOfOrder = all
        outOfOrder.swapAt(7, 8)
        #expect(throws: (any Error).self) { try verify(outOfOrder) }
    }

    @Test func aSanitizerReportCannotHideBehindCompletedTests() throws {
        let all = run(first) + run(second)
        #expect(try verify(all, console: "Building with ThreadSanitizer") == 2)
        for report in [
            "==941==ERROR: AddressSanitizer: heap-use-after-free",
            "WARNING: ThreadSanitizer: data race (pid=941)",
            "SUMMARY: ThreadSanitizer: Swift access race",
            "AddressSanitizer:DEADLYSIGNAL",
        ] {
            #expect(throws: (any Error).self) { try verify(all, console: report) }
        }
    }

    @Test func skippedCancelledAndUnfinishedCasesFail() throws {
        for kind in [
            "testSkipped", "issueRecorded", "testCancelled", "testCaseCancelled", "testCaseStarted",
            "testCaseEnded",
        ] {
            var rows = run(first) + run(second)
            rows.insert(event(kind, second), at: 8)
            #expect(throws: (any Error).self) { try verify(rows) }
        }
        var rows = run(first) + parameterized(second, count: 1)
        rows.insert(contentsOf: [event("testCaseStarted", second), event("testCaseEnded", second)], at: 8)
        #expect(try verify(rows) == 2)
    }

    @Test func aFilterRequiresAMatchingFunctionAndPermitsAnEmptySiblingRun() throws {
        let rows = run(second) + [event("runStarted"), event("runEnded")]
        #expect(try verify(rows, filter: "Two") == 1)
        #expect(throws: (any Error).self) { try verify(rows, filter: "One") }
        #expect(throws: (any Error).self) { try verify([], filter: "Neither") }
    }

    @Test func aParameterizedFunctionMustRunAtLeastOneCompleteCase() throws {
        var rows = parameterized(first, count: 2)
        #expect(throws: (any Error).self) { try verify(rows, discovery: first) }
        let pair = [event("testCaseStarted", first), event("testCaseEnded", first)]
        rows.insert(contentsOf: pair + pair, at: 3)
        #expect(try verify(rows, discovery: first) == 1)
    }

    @Test func aBalancedPairCanStillBeMissingOrDuplicated() throws {
        let start = event("testCaseStarted", first)
        let end = event("testCaseEnded", first)
        for count in [1, 2, 3] {
            var rows = parameterized(first, count: count)
            rows.insert(contentsOf: [start, start, end, end], at: 3)
            if count == 2 {
                #expect(try verify(rows, discovery: first) == 1)
            } else {
                #expect(throws: (any Error).self) { try verify(rows, discovery: first) }
            }
        }
        var one = parameterized(first, count: 1)
        one.insert(contentsOf: [start, end], at: 3)
        #expect(try verify(one, discovery: first) == 1)
        one[5] = event("testEnded", first, text: "Test first passed after 0.012 seconds.")
        #expect(throws: (any Error).self) { try verify(one, discovery: first) }

        var unexpected = run(first)
        unexpected.insert(contentsOf: [start, end], at: 3)
        #expect(throws: (any Error).self) { try verify(unexpected, discovery: first) }
    }

    @Test func endEventsNeedAPassingResultEvenWithoutAnIssueEvent() throws {
        for (index, kind, id) in [(3, "testEnded", first), (4, "runEnded", nil)] {
            for symbol in ["fail", "skip", "unknown"] {
                var rows = run(first)
                rows[index] = event(kind, id, symbol: symbol, text: "Failed.")
                #expect(throws: (any Error).self) { try verify(rows, discovery: first) }
            }
            var absent = run(first)
            absent[index] = event(kind, id).replacingOccurrences(
                of: #","messages":[{"symbol":"pass","text":"Passed."}]"#, with: "")
            #expect(throws: (any Error).self) { try verify(absent, discovery: first) }
        }
    }

    private let started = "Test Case '-[Example.Sample testWidget]' started."
    private let passed = "Test Case '-[Example.Sample testWidget]' passed (0.01 seconds)."
    private let opened = "Test Suite 'Example.xctest' started at 2026-01-01 10:15:29.000."
    private let suite = "Test Suite 'Example.xctest' passed at 2026-01-01 10:15:30.000."
    private var discovered: String { first + "\nExample.Sample/testWidget\n" }

    @Test func aMissingXCTestCannotHideBehindSwiftTesting() throws {
        let valid = [opened, started, passed, suite]
        #expect(try verify(run(first), discovery: discovered, console: valid.joined(separator: "\n")) == 2)
        for lines in [
            [], [opened, passed, suite], [opened, started, passed], [opened, started, passed, passed, suite],
            [opened, suite, started, passed],
            [opened, started, String(passed.dropLast()), suite],
            [opened, started, passed, passed.replacingOccurrences(of: "passed", with: "skipped"), suite],
            [opened, started, passed, suite.replacingOccurrences(of: "Example", with: "Unrelated")],
        ] {
            #expect(throws: (any Error).self) {
                try verify(run(first), discovery: discovered, console: lines.joined(separator: "\n"))
            }
        }
    }

    @Test func anXCTestCaseMustFinishInsideOneSuccessfulBundleRun() throws {
        let failed = suite.replacingOccurrences(of: "passed", with: "failed")
        for lines in [
            [started, passed, suite], [started, opened, passed, suite],
            [opened, opened, started, passed, suite], [opened, started, passed, suite, suite],
            [opened, started, passed, failed, suite], [opened, started, passed, suite, failed],
            [opened, started, passed, failed, opened, suite],
        ] {
            #expect(throws: (any Error).self) {
                try verify(run(first), discovery: discovered, console: lines.joined(separator: "\n"))
            }
        }
    }

    @Test func combinedXCTestBundlesNeedAnIndependentProductMapping() throws {
        func plan(_ products: [String], _ dependencies: [String: [String]]) throws -> Data {
            try JSONSerialization.data(withJSONObject: [
                "builtTestProducts": products.map { ["productName": $0] },
                "targetDependencyMap": dependencies,
            ])
        }
        let name = "TagsPackageTests"
        let other = "OtherPackageTests"
        let modules = [name: ["Example", "ExampleKit"], other: ["Other"]]
        let metadata = try plan([name, other], modules)
        let original = [opened, started, passed, suite].joined(separator: "\n")
        let combined = original.replacingOccurrences(of: "Example.xctest", with: name + ".xctest")
        #expect(
            try verify(run(first), discovery: discovered, console: combined, buildDescription: metadata) == 2)
        #expect(throws: (any Error).self) {
            try verify(run(first), discovery: discovered, console: combined)
        }
        #expect(throws: (any Error).self) {
            try verify(run(first), discovery: discovered, console: original, buildDescription: metadata)
        }
        for invalid in [
            Data("{}".utf8), try plan([other], modules), try plan([name], [name: ["ExampleKit"]]),
            try plan([name, other], [name: ["Example"], other: ["Example"]]),
        ] {
            #expect(throws: (any Error).self) {
                try verify(run(first), discovery: discovered, console: combined, buildDescription: invalid)
            }
        }
    }

    @Test func aFilterCanSelectOnlyXCTest() throws {
        let rows = [event("runStarted"), event("runEnded")]
        let log = [opened, started, passed, suite].joined(separator: "\n")
        #expect(try verify(rows, discovery: discovered, console: log, filter: "testWidget") == 1)
        #expect(throws: (any Error).self) { try verify(rows, discovery: discovered, console: log) }
        #expect(throws: (any Error).self) { try verify(rows, discovery: discovered, filter: "testWidget") }
    }
}
