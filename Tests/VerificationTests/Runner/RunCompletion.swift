import Foundation

/// Verify this repository's SwiftPM test invocations from outside the test
/// process. A stopped main run loop can otherwise exit successfully in mid-test.
struct RunCompletion {
    private struct Failure: Error, CustomStringConvertible {
        let description: String
        init(_ description: String) { self.description = description }
    }

    private struct Record: Decodable {
        struct Message: Decodable {
            let symbol: String?
            let text: String
        }

        struct Payload: Decodable {
            let kind: String
            let id: String?
            let testID: String?
            let isParameterized: Bool?
            let messages: [Message]?
        }
        let kind: String
        let payload: Payload
    }

    private var running = false
    private var declared = Set<String>()
    private var active = Set<String>()
    private var finished = Set<String>()
    private var functions = Set<String>()
    private var caseTotals: [String: Int] = [:]
    private var cases: [String: Int] = [:]

    // A test argument can contain U+0085, U+2028 or U+2029 even in JSON.
    // Swift treats CRLF as a single Character.
    private static func isRecordBoundary(_ character: Character) -> Bool {
        character == "\n" || character == "\r\n"
    }

    static func verify(
        discovery: String, events: String, console: String, filter: String, buildDescription: Data? = nil
    ) throws -> Int {
        // A runtime diagnostic can accompany passing tests if the sanitizer
        // has been configured to exit successfully after reporting a problem.
        for tool in ["AddressSanitizer", "ThreadSanitizer"] {
            let markers = ["ERROR: ", "WARNING: ", "SUMMARY: "].map { $0 + tool + ":" }
            if markers.contains(where: { console.contains($0) }) || console.contains(tool + ":DEADLYSIGNAL") {
                throw Failure("\(tool) reported a problem. Inspect this run's console.log.")
            }
        }
        let names = discovery.split(whereSeparator: isRecordBoundary).map(String.init).filter {
            filter.isEmpty || $0.range(of: filter, options: .regularExpression) != nil
        }
        guard !names.isEmpty, Set(names).count == names.count else {
            throw Failure("Expected a nonempty, unique test list. Check the filter and SwiftPM discovery.")
        }

        var check = RunCompletion()
        let decoder = JSONDecoder()
        for line in events.split(whereSeparator: isRecordBoundary) {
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
        try requireXCTest(Set(names).subtracting(expected), in: console, buildDescription: buildDescription)
        return names.count
    }

    // SwiftPM's native build system groups test modules in a package product.
    // Use its build plan, independently of the suite names printed by XCTest.
    private struct BuildDescription: Decodable {
        struct Product: Decodable { let productName: String }
        let builtTestProducts: [Product]
        let targetDependencyMap: [String: [String]]

        func product(for module: String) throws -> String {
            let matches = builtTestProducts.filter {
                $0.productName == module || targetDependencyMap[$0.productName]?.contains(module) == true
            }
            guard matches.count == 1, let product = matches.first, !product.productName.isEmpty else {
                throw Failure("Expected one SwiftPM test product containing \(module).")
            }
            return product.productName
        }
    }

    private static func requireXCTest(
        _ names: Set<String>, in console: String, buildDescription: Data?
    ) throws {
        let lines = console.split(whereSeparator: isRecordBoundary)
        let cases = lines.indices.filter { lines[$0].hasPrefix("Test Case '-[") }
        guard cases.count == names.count * 2 else {
            throw Failure("Missing, repeated or unexpected XCTest results.")
        }
        guard !names.isEmpty else { return }
        let build = try buildDescription.map { try JSONDecoder().decode(BuildDescription.self, from: $0) }
        for name in names {
            let method = name.replacingOccurrences(of: "/", with: " ")
            let prefix = "Test Case '-[\(method)]' "
            let module = String(name.prefix { $0 != "." })
            let product = try build?.product(for: module) ?? module
            let suite = "Test Suite '\(product).xctest' "
            let boundaries = lines.indices.filter { lines[$0].hasPrefix(suite) }
            let matched = cases.filter { lines[$0].hasPrefix(prefix) }
            guard boundaries.count == 2, matched.count == 2,
                boundaries[0] < matched[0], matched[1] < boundaries[1],
                lines[boundaries[0]].hasPrefix(suite + "started at "),
                lines[boundaries[1]].hasPrefix(suite + "passed at "),
                lines[matched[0]] == prefix + "started.",
                lines[matched[1]].hasPrefix(prefix + "passed ("), lines[matched[1]].hasSuffix(")."),
                lines[boundaries[0]].hasSuffix("."), lines[boundaries[1]].hasSuffix(".")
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
                if body.isParameterized == true { caseTotals[id] = 0 }
            } else if body.kind != "suite" {
                throw Failure("Unknown test kind \(body.kind).")
            }
            return
        }
        guard record.kind == "event" else { throw Failure("Unexpected record \(record.kind).") }
        if body.kind == "runEnded" || body.kind == "testEnded" {
            // A closed event and a successful result are different facts.
            // Reject a missing or contradictory result even if no issue was exported.
            guard let messages = body.messages, messages.count == 1,
                let message = messages.first, message.symbol == "pass"
            else { throw Failure("Missing a successful \(body.kind) result.") }
            if let id = body.testID, let total = caseTotals[id] {
                // The event format has no structured total for a parameterized
                // function. Compare the independent summary in both tested
                // toolchains with the completed pairs, including concurrent cases.
                let suffix = " with \(total) test case\(total == 1 ? "" : "s")"
                guard total > 0, let marker = message.text.range(of: " passed after ", options: .backwards),
                    message.text[..<marker.lowerBound].hasSuffix(suffix)
                else { throw Failure("Could not confirm \(total) parameter cases for \(id).") }
            }
        }
        switch body.kind {
        case "runStarted" where !running:
            running = true
        case "runEnded" where running && declared == finished:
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
        case "testCaseStarted" where active.contains(id) && caseTotals[id] != nil:
            cases[id, default: 0] += 1
        case "testCaseEnded" where active.contains(id) && cases[id, default: 0] > 0:
            cases[id, default: 0] -= 1
            caseTotals[id, default: 0] += 1
        case "testEnded" where cases[id, default: 0] == 0 && active.remove(id) != nil:
            finished.insert(id)
        case "valueAttached" where active.contains(id):
            return
        default:
            throw Failure("Unexpected \(event) for \(id).")
        }
    }
}
