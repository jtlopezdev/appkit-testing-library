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

    private struct Export: Decodable {
        struct Attachment: Decodable {
            let exportedFileName, suggestedHumanReadableName: String
            let isAssociatedWithFailure: Bool
        }

        let testIdentifier: String
        let attachments: [Attachment]
    }

    private static func checkExport(_ file: URL, operatingSystem: String, architecture: String) throws {
        let attachments = file.deletingLastPathComponent()
        let summary = attachments.deletingLastPathComponent().appendingPathComponent("summary.json")
        let result = try JSONDecoder().decode(UISummary.self, from: Data(contentsOf: summary))
        _ = try result.checkedFinish(operatingSystem: operatingSystem, architecture: architecture)

        let manifest = attachments.appendingPathComponent("manifest.json")
        let exports = try JSONDecoder().decode([Export].self, from: Data(contentsOf: manifest))
        guard exports.count == 1, let run = exports.first, run.testIdentifier == "SheetTests/testSheets()",
            run.attachments.count == 1, let item = run.attachments.first, !item.isAssociatedWithFailure,
            item.exportedFileName == file.lastPathComponent, file.pathExtension == "json",
            item.suggestedHumanReadableName.hasPrefix("controller-observations_"),
            item.suggestedHumanReadableName.hasSuffix(".json")
        else { throw Discrepancy("Expected one observation attachment from SheetTests") }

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
                throw Discrepancy("Unknown negative control")
            }
            fault = selected
            files = files.dropFirst(2)
        }
        let inputs = Array(files)
        guard inputs.count == 1 || inputs.count == 4 else {
            throw Discrepancy(
                "Expected a hidden trace, optionally followed by a visible trace, OS and architecture")
        }
        if inputs.count == 4 {
            try checkExport(
                URL(fileURLWithPath: inputs[1]), operatingSystem: inputs[2], architecture: inputs[3])
        }
        let batches = try inputs.prefix(2).map { path in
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
            guard batch.count == expected.count else { throw Discrepancy("Incomplete \(source) run") }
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
                    throw Discrepancy("\(context) submission was \(trace.request)")
                }
                let downs = visible ? (method == "click" ? 2 : 1) : 0
                let keys = visible && method == "return" ? 1 : 0
                guard trace.downs == downs, trace.returns == keys else {
                    throw Discrepancy("\(context) mouse-downs \(trace.downs), Returns \(trace.returns)")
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
                guard steps.count == trace.samples.count else {
                    throw Discrepancy("\(context) incomplete edits")
                }
                for (wanted, observed) in zip(steps, trace.samples) {
                    let exposed =
                        (fault == .prefix && ["prefix", "back"].contains(wanted.step))
                        || (fault == .restored && wanted.step == "restored")
                    let target = exposed ? Sample(wanted.step, wanted.text, true, wanted.cancel) : wanted
                    if target != wanted { differences += 1 }
                    if target != observed {
                        throw Discrepancy("\(context) expected \(target) and got \(observed)")
                    }
                }
                guard batches[0][index].samples == trace.samples else {
                    throw Discrepancy("\(context) edits differ")
                }
            }
            if let fault {
                guard differences == (fault == .stale ? 2 : 4) else {
                    throw Discrepancy("Missing predicted failures")
                }
                print(
                    "Detected \(differences) predicted differences for \(fault.rawValue) in \(source) data.")
            }
            print(
                "Verified \(source) controls, \(batch.count) traces, \(batch.flatMap(\.samples).count) edit samples."
            )
        }
    }
}
