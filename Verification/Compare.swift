import Foundation

/// Never include device identifiers, developer paths, screenshots or XCTest logs.
private struct Report: Encodable {
    let schema = 2
    let date = Date()
    let revision: String
    let cleanCheckout: Bool
    let operatingSystem: String
    let architecture: String
    let xcode: String
    let swift: String
    let proof: Proof
}

@main
enum Compare {
    static func main() {
        do {
            try run()
        } catch {
            FileHandle.standardError.write(Data("Comparison failed. \(error)\n".utf8))
            exit(1)
        }
    }

    static func run() throws {
        let args = CommandLine.arguments
        guard args.count == 8 else {
            throw Discrepancy("Use make compare from the package directory.")
        }
        let directory = URL(fileURLWithPath: args[1], isDirectory: true)
        func read<T: Decodable>(_ path: String) throws -> T {
            let data = try Data(contentsOf: directory.appendingPathComponent(path))
            return try JSONDecoder().decode(T.self, from: data)
        }
        let summary: UISummary = try read("summary.json")
        try summary.check()
        let manifest: [UIManifest] = try read("attachments/manifest.json")
        let attachment = try UIManifest.file(from: manifest)
        let hidden: [Run] = try read("hidden.json")
        let visible: [Run] = try read("attachments/" + attachment)
        let proof = try Proof(hidden: hidden, visible: visible)
        let report = Report(
            revision: args[2], cleanCheckout: args[3] == "clean",
            operatingSystem: args[4], architecture: args[5], xcode: args[6], swift: args[7], proof: proof
        )
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        let output = directory.appendingPathComponent("report.json")
        var data = try encoder.encode(report)
        data.append(10)
        try data.write(to: output, options: .atomic)
        for scenario in proof.scenarios {
            let changes = scenario.differences.map(\.key).joined(separator: ", ")
            print("PASS  \(scenario.fault.rawValue)  \(scenario.compared) observations  \(changes)")
        }
        print("Matched \(proof.observationsPerDriver) observations per driver. Mouse-down checks passed.")
        let gap = proof.pointerOnlyFault
        print(
            "EXPECTED GAP  \(gap.control) left selection \(gap.afterAccessibilityPress) after AX press and \(gap.afterMouseClick) after a mouse click."
        )
        print("Report saved to \(output.path)")
    }
}
