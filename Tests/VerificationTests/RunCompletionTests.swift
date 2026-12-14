import Foundation
import Testing

struct RunCompletionTests {
    private let first = "One.A/first()"
    private let second = "Two.B/second()"
    private var list: String { first + "\n" + second + "\n" }

    private func event(_ kind: String, _ name: String? = nil) -> String {
        let id = name.map { #","testID":"\#($0)/File.swift:4:2""# } ?? ""
        return #"{"kind":"event","payload":{"kind":"\#(kind)"\#(id)}}"#
    }

    private func run(_ name: String) -> [String] {
        [
            #"{"kind":"test","payload":{"kind":"function","id":"\#(name)/File.swift:4:2"}}"#,
            event("runStarted"), event("testStarted", name), event("testEnded", name), event("runEnded"),
        ]
    }

    private func verify(
        _ records: [String], discovery: String? = nil, console: String = "", filter: String = ""
    ) throws -> Int {
        try RunCompletion.verify(
            discovery: discovery ?? list, events: records.joined(separator: "\n"), console: console,
            filter: filter)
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
        var rows = run(first) + run(second)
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
        var rows = run(first)
        rows[0] = rows[0].replacingOccurrences(
            of: #""kind":"function""#, with: #""kind":"function","isParameterized":true"#)
        #expect(throws: (any Error).self) { try verify(rows, discovery: first) }
        let pair = [event("testCaseStarted", first), event("testCaseEnded", first)]
        rows.insert(contentsOf: pair + pair, at: 3)
        #expect(try verify(rows, discovery: first) == 1)
    }

    private let started = "Test Case '-[Example.Sample testWidget]' started."
    private let passed = "Test Case '-[Example.Sample testWidget]' passed (0.01 seconds)."
    private let suite = "Test Suite 'Example.xctest' passed at 2026-01-01 10:15:30.000."
    private var discovered: String { first + "\nExample.Sample/testWidget\n" }

    @Test func aMissingXCTestCannotHideBehindSwiftTesting() throws {
        let valid = [started, passed, suite]
        #expect(try verify(run(first), discovery: discovered, console: valid.joined(separator: "\n")) == 2)
        for lines in [
            [], [passed, suite], [started, passed], [started, passed, passed, suite],
            [suite, started, passed],
            [started, String(passed.dropLast()), suite],
            [started, passed, passed.replacingOccurrences(of: "passed", with: "skipped"), suite],
            [started, passed, suite.replacingOccurrences(of: "Example", with: "Unrelated")],
        ] {
            #expect(throws: (any Error).self) {
                try verify(run(first), discovery: discovered, console: lines.joined(separator: "\n"))
            }
        }
    }

    @Test func aFilterCanSelectOnlyXCTest() throws {
        let rows = [event("runStarted"), event("runEnded")]
        let log = [started, passed, suite].joined(separator: "\n")
        #expect(try verify(rows, discovery: discovered, console: log, filter: "testWidget") == 1)
        #expect(throws: (any Error).self) { try verify(rows, discovery: discovered, console: log) }
        #expect(throws: (any Error).self) { try verify(rows, discovery: discovered, filter: "testWidget") }
    }
}
