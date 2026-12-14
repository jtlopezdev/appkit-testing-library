import Foundation

/// Verify this repository's SwiftPM test invocations from outside the test
/// process. A stopped main run loop can otherwise exit successfully in mid-test.
struct RunCompletion {
    private struct Failure: Error, CustomStringConvertible {
        let description: String
        init(_ description: String) { self.description = description }
    }

    private struct Record: Decodable {
        struct Payload: Decodable {
            let kind: String
            let id: String?
            let testID: String?
            let isParameterized: Bool?
        }
        let kind: String
        let payload: Payload
    }

    private var running = false
    private var declared = Set<String>()
    private var active = Set<String>()
    private var finished = Set<String>()
    private var functions = Set<String>()
    private var awaitingCases = Set<String>()
    private var cases: [String: Int] = [:]

    static func verify(discovery: String, events: String, console: String, filter: String) throws -> Int {
        // A runtime diagnostic can accompany passing tests if the sanitizer
        // has been configured to exit successfully after reporting a problem.
        for tool in ["AddressSanitizer", "ThreadSanitizer"] {
            let markers = ["ERROR: ", "WARNING: ", "SUMMARY: "].map { $0 + tool + ":" }
            if markers.contains(where: { console.contains($0) }) || console.contains(tool + ":DEADLYSIGNAL") {
                throw Failure("\(tool) reported a problem. Inspect this run's console.log.")
            }
        }
        let names = discovery.split(whereSeparator: \.isNewline).map(String.init).filter {
            filter.isEmpty || $0.range(of: filter, options: .regularExpression) != nil
        }
        guard !names.isEmpty, Set(names).count == names.count else {
            throw Failure("Expected a nonempty, unique test list. Check the filter and SwiftPM discovery.")
        }

        var check = RunCompletion()
        let decoder = JSONDecoder()
        for line in events.split(whereSeparator: \.isNewline) {
            try check.consume(decoder.decode(Record.self, from: Data(line.utf8)))
        }
        guard !check.running, check.declared == check.finished else {
            throw Failure("Missing Swift Testing results or runEnded. The process may have exited early.")
        }

        // SwiftPM lists Swift functions with parentheses and XCTest methods
        // without them. XCTest doesn't participate in the Swift Testing stream.
        let expected = Set(names.filter { $0.hasSuffix(")") })
        guard check.functions == expected else {
            let mismatch = check.functions.symmetricDifference(expected).sorted().prefix(4)
            throw Failure("Discovery and completion differ for \(mismatch.joined(separator: ", ")).")
        }
        try requireXCTest(Set(names).subtracting(expected), in: console)
        return names.count
    }

    private static func requireXCTest(_ names: Set<String>, in console: String) throws {
        let lines = console.split(whereSeparator: \.isNewline)
        let cases = lines.indices.filter { lines[$0].hasPrefix("Test Case '-[") }
        guard cases.count == names.count * 2 else {
            throw Failure("Missing, repeated or unexpected XCTest results.")
        }
        for name in names {
            let method = name.replacingOccurrences(of: "/", with: " ")
            let prefix = "Test Case '-[\(method)]' "
            let product = name.prefix { $0 != "." }
            let matched = cases.filter { lines[$0].hasPrefix(prefix) }
            guard matched.count == 2, lines[matched[0]] == prefix + "started.",
                lines[matched[1]].hasPrefix(prefix + "passed ("), lines[matched[1]].hasSuffix(")."),
                lines.suffix(from: matched[1] + 1).contains(where: {
                    $0.hasPrefix("Test Suite '\(product).xctest' passed at ")
                })
            else {
                throw Failure("Expected a start, complete pass and passing XCTest suite for \(name).")
            }
        }
    }

    private mutating func consume(_ record: Record) throws {
        let body = record.payload
        if record.kind == "test" {
            guard let id = body.id, declared.insert(id).inserted else {
                throw Failure("Invalid or repeated test declaration.")
            }
            if body.kind == "function" {
                // SwiftPM list omits the source-location suffix in event IDs.
                guard let slash = id.lastIndex(of: "/"), functions.insert(String(id[..<slash])).inserted
                else {
                    throw Failure("Invalid or repeated test function \(id).")
                }
                if body.isParameterized == true { awaitingCases.insert(id) }
            } else if body.kind != "suite" {
                throw Failure("Unknown test kind \(body.kind).")
            }
            return
        }
        guard record.kind == "event" else { throw Failure("Unexpected record \(record.kind).") }
        switch body.kind {
        case "runStarted" where !running:
            running = true
        case "runEnded" where running && declared == finished && awaitingCases.isEmpty:
            running = false
        default:
            guard running, let id = body.testID, declared.contains(id) else {
                throw Failure("Incomplete or unexpected event \(body.kind).")
            }
            try consume(body.kind, for: id)
        }
    }

    private mutating func consume(_ event: String, for id: String) throws {
        switch event {
        case "testStarted" where !finished.contains(id) && active.insert(id).inserted:
            return
        case "testCaseStarted" where active.contains(id):
            awaitingCases.remove(id)
            cases[id, default: 0] += 1
        case "testCaseEnded" where active.contains(id) && cases[id, default: 0] > 0:
            cases[id, default: 0] -= 1
        case "testEnded" where cases[id, default: 0] == 0 && active.remove(id) != nil:
            finished.insert(id)
        case "valueAttached" where active.contains(id):
            return
        default:
            throw Failure("Unexpected \(event) for \(id).")
        }
    }
}
