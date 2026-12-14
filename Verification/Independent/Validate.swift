import Foundation

@main
struct Compare {
    static func main() {
        do {
            try check()
        } catch {
            FileHandle.standardError.write(Data("Independent comparison failed. \(error)\n".utf8))
            exit(1)
        }
    }

    private struct Summary: Decodable {
        struct Warning: Decodable {
            let issueType: String
        }

        let result: String
        let totalTestCount, passedTests, failedTests, skippedTests, expectedFailures: Int
        let runtimeWarnings: [Warning]?
    }

    private struct Export: Decodable {
        struct Attachment: Decodable {
            let exportedFileName, suggestedHumanReadableName: String
            let isAssociatedWithFailure: Bool
        }

        let testIdentifier: String
        let attachments: [Attachment]
    }

    private static func checkExport(_ file: URL) throws {
        let attachments = file.deletingLastPathComponent()
        let summary = attachments.deletingLastPathComponent().appendingPathComponent("summary.json")
        let result = try JSONDecoder().decode(Summary.self, from: Data(contentsOf: summary))
        guard result.result == "Passed", result.totalTestCount == 1, result.passedTests == 1,
            result.failedTests == 0, result.skippedTests == 0, result.expectedFailures == 0
        else { throw Failure("Expected a single completed UI test") }

        let manifest = attachments.appendingPathComponent("manifest.json")
        let exports = try JSONDecoder().decode([Export].self, from: Data(contentsOf: manifest))
        guard exports.count == 1, let run = exports.first, run.testIdentifier == "SheetTests/testSheets()",
            run.attachments.count == 1, let item = run.attachments.first, !item.isAssociatedWithFailure,
            item.exportedFileName == file.lastPathComponent, file.pathExtension == "json",
            item.suggestedHumanReadableName.hasPrefix("controller-observations_"),
            item.suggestedHumanReadableName.hasSuffix(".json")
        else { throw Failure("Expected one observation attachment from SheetTests") }

        let warnings = result.runtimeWarnings.map { String($0.count) } ?? "unknown"
        print("Xcode reported \(warnings) runtime warnings.")
    }

    private enum Fault: String {
        case prefix, restored, stale
    }

    private static func check() throws {
        var files = CommandLine.arguments.dropFirst()
        var fault: Fault?
        if files.first == "--fault" {
            guard files.count >= 3, let name = files.dropFirst().first, let selected = Fault(rawValue: name)
            else {
                throw Failure("Unknown negative control")
            }
            fault = selected
            files = files.dropFirst(2)
        }
        guard files.count == 1 || files.count == 2 else { throw Failure("Expected one or two inputs") }
        if files.count == 2, let exported = files.last { try checkExport(URL(fileURLWithPath: exported)) }
        let batches = try files.map { path in
            try JSONDecoder().decode([Trace].self, from: Data(contentsOf: URL(fileURLWithPath: path)))
        }
        let expected = [
            ("url", "click"), ("url", "return"), ("file", "click"),
            ("file", "return"), ("torrent", "click"), ("torrent", "return"),
        ]
        for (lane, batch) in batches.enumerated() {
            var differences = 0
            let visible = lane == 1
            let source = visible ? "visible" : "hidden"
            guard batch.count == expected.count else { throw Failure("Incomplete \(source) run") }
            for (index, pair) in expected.enumerated() {
                let (form, method) = pair
                let trace = batch[index]
                let context = "\(source) \(form) \(method)"
                let stale = fault == .stale && form == "file"
                if stale { differences += 1 }
                let request =
                    form == "url"
                    ? (visible ? "1 accepted https://example.invalid" : "None")
                    : "1 \(form) \(stale ? "notes" : "report")"
                guard trace.scenario == form, trace.method == method, trace.request == request else {
                    throw Failure("\(context) submission was \(trace.request)")
                }
                let downs = visible ? (method == "click" ? 2 : 1) : 0
                let keys = visible && method == "return" ? 1 : 0
                guard trace.downs == downs, trace.returns == keys else {
                    throw Failure("\(context) mouse-downs \(trace.downs), Returns \(trace.returns)")
                }
                let original = form == "file" ? "notes" : "draft"
                let steps =
                    form == "url"
                    ? [
                        Sample("start", "", false, true),
                        Sample("scheme", "https", true, true),
                        Sample("colon", "https:", true, true),
                        Sample("slash", "https:/", true, true),
                        Sample("prefix", "https://", false, true),
                        Sample("suffix", "https://x", true, true),
                        Sample("back", "https://", false, true),
                        Sample("complete", "https://example.invalid", true, true),
                    ]
                    : [
                        Sample("start", original, false, true),
                        Sample("changed", original + "x", true, true),
                        Sample("restored", original, false, true),
                        Sample("empty", "", false, true),
                        Sample("complete", "report", true, true),
                    ]
                guard steps.count == trace.samples.count else { throw Failure("\(context) incomplete edits") }
                for (wanted, observed) in zip(steps, trace.samples) {
                    let exposed =
                        (fault == .prefix && ["prefix", "back"].contains(wanted.step))
                        || (fault == .restored && wanted.step == "restored")
                    let target = exposed ? Sample(wanted.step, wanted.text, true, wanted.cancel) : wanted
                    if target != wanted { differences += 1 }
                    if target != observed {
                        throw Failure("\(context) expected \(target) and got \(observed)")
                    }
                }
                guard batches[0][index].samples == trace.samples else {
                    throw Failure("\(context) edits differ")
                }
            }
            if let fault {
                guard differences == (fault == .stale ? 2 : 4) else {
                    throw Failure("Missing predicted failures")
                }
                print(
                    "Detected \(differences) predicted differences for \(fault.rawValue) in \(source) data.")
            }
            print(
                "Verified \(source) controls, \(batch.count) traces, \(batch.flatMap(\.samples).count) edit samples."
            )
        }
    }

    private struct Failure: Error, CustomStringConvertible {
        let description: String
        init(_ message: String) { description = message }
    }
}
