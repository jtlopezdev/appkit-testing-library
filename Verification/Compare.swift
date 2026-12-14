import Foundation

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
        let probe = args.count == 3 && args[2] == "--probe"
        guard probe || args.count == 8 else {
            throw Discrepancy("Use make compare or make desktop-probe from the package directory.")
        }
        let directory = URL(fileURLWithPath: args[1], isDirectory: true)
        func read<T: Decodable>(_ path: String) throws -> T {
            let data = try Data(contentsOf: directory.appendingPathComponent(path))
            return try JSONDecoder().decode(T.self, from: data)
        }
        let summary: UISummary = try read("summary.json")
        try summary.check()
        let manifest: [UIManifest] = try read("attachments/manifest.json")
        let attachment = try UIManifest.file(from: manifest, for: probe ? .desktopProbe : .comparison)
        let visible: [Run] = try read("attachments/" + attachment)
        if probe {
            try validateDesktopProbe(visible)
            print("DESKTOP  Clicks, typing, Delete, Tab, Shift-Tab and Return matched the task form.")
            print("Xcode runtime warnings: \(summary.runtimeWarnings.map { String($0.count) } ?? "unknown").")
            print("This checks the runner only. No paired report was created.")
            return
        }
        let hidden: [Run] = try read("hidden.json")
        let proof = try Proof(hidden: hidden, visible: visible)
        let center: Run = try read("center-order.json")
        try proof.verifyCenterOrder(center)
        let report = Report(
            schema: 3, date: Date(), revision: args[2], cleanCheckout: args[3] == "clean",
            operatingSystem: args[4], architecture: args[5], xcode: args[6], swift: args[7], proof: proof,
            runtimeWarningCount: summary.runtimeWarnings?.count
        )
        try report.requireProvenance()
        let rejected = try challengeComparison(hidden: hidden, visible: visible, exhaustive: true)
        let faults = proof.scenarios.count - proof.baselines.count
        guard rejected == 3 * (5 * proof.observationsPerDriver + faults),
            try Proof(hidden: hidden, visible: visible) == proof
        else { throw Discrepancy("Incomplete comparison challenge or changed input.") }
        print("CHALLENGE  Rejected \(rejected) alterations to the raw exports.")
        let probes = try challengeProbes(hidden: hidden, visible: visible, center: center, exhaustive: true)
        guard probes == ProbeCounts(fields: 21, hidden: 6444, visible: 6338, center: 251, unchangedSwaps: 23)
        else { throw Discrepancy("Incomplete probe challenge. \(probes)") }
        print("PROBES  Rejected \(probes.rejected) changes. \(probes.unchangedSwaps) swaps had no effect.")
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
        print(try proof.singleResultReview())
        print(report.warningNotice)
        print(try proof.historySummary())
        let gap = proof.pointerOnlyFault
        print(
            "EXPECTED GAP  \(gap.control) left selection \(gap.afterAccessibilityPress) after AX press and \(gap.afterMouseClick) after a mouse click."
        )
        print("CARET  A fresh order using center placement matched the clicked Note with zero mouse-downs.")
        print(
            "EXPECTED GAP  After printing the label, the Sender mouse handler produced q instead of seedxq. Intercepting Command-A then produced qn instead of n."
        )
        print("HANDLERS  The local picker matched the visible click, including the broken Clear handler.")
        print("VISIBLE ONLY  Archive button pixels confirmed the resting and stuck highlights.")
        print(
            "NAMES  The local button check and XCUITest description audit both identified the missing Archive label."
        )
        print(
            "EXPECTED GAP  Arrow flags omitted numericPad in XCUITest. The function-only run matched all draft events."
        )
        let menu = proof.menuRoutingFault
        print(
            "EXPECTED GAP  Declining a shortcut produced \(menu.localEquivalent.effect ?? "no result") locally and \(menu.visibleShortcut.effect ?? "no result") through the application."
        )
        let routing = proof.windowRoutingFault
        print(
            "EXPECTED GAP  Undo had \(routing.localHandlers.route ?? "no route") locally and \(routing.visibleClick.route ?? "no route") through the window."
        )
        print(
            "VISIBLE ONLY  Stepper up and down and Team selection fired three changes. Quiet attempts were refused with zero changes."
        )
        print(
            "EXPECTED GAP  Typing after focus replaced seed with x. A center click appended x. Right Arrow before typing gave seedx on both paths."
        )
        print(
            "EXPECTED GAP  Return in the app committed the title before Review. The direct shortcut left it uncommitted."
        )
        print(
            "EXPECTED GAP  Link handled Command-K directly. The parent intercepted it in the application."
        )
        print(
            "EXPECTED GAP  The note received eight shortcut offers before focus and eight during editing. Intercepting the heading's Command-Left produced Log! visibly and !Log locally."
        )
        print("VISIBLE ONLY  Command-Down opened the search menu and Down opened the combo box list.")
        print("Report saved to \(output.path)")
    }
}
