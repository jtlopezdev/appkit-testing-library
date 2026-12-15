import Foundation

@main
enum Compare {
    static func main() {
        do {
            try run()
        } catch {
            // Preserve print order when a build log combines stdout and stderr.
            fflush(nil)
            FileHandle.standardError.write(Data("Comparison failed. \(error)\n".utf8))
            exit(1)
        }
    }

    private static func describeStudy(_ hidden: [LocalPlacement], _ visible: [VisiblePlacement]) throws {
        let outcomes = try classifyPlacements(hidden, visible)
        let layouts = CaretLayout.all
        let clicks = visible.filter { $0.waitingForClick != nil }.count
        let keys = visible.filter { $0.waitingForKey != nil }.count
        print("WINDOWS  Paused before \(clicks) clicks and \(keys) keys.")
        var start = 0
        for group in [CaretLayout.first, CaretLayout.second, CaretLayout.third] {
            let results = outcomes[start..<(start + group.count)]
            let tally = PlacementOutcome.allCases.map { outcome in
                "\(outcome.rawValue) \(results.filter { $0 == outcome }.count)"
            }
            print("CARET  \(group.count) layouts, \(tally.joined(separator: ", ")).")
            for i in results.indices where outcomes[i] != .matched {
                let actual = visible[i].clicked.selection?.location ?? NSNotFound
                print(
                    "  \(layouts[i].id) \(outcomes[i].rawValue), exact \(hidden[i].exact.offset), click \(actual)"
                )
            }
            start += group.count
        }
        try requirePlacementEvidence(outcomes)
    }

    static func run() throws {
        let args = CommandLine.arguments
        let test: UIManifest.Test
        switch args.count {
        case 5 where args[2] == "--probe": test = .desktopProbe
        case 5 where args[2] == "--carets": test = .caretStudy
        case 5 where args[2] == "--checkboxes": test = .checkboxStudy
        case 5 where args[2] == "--fitted": test = .fittedStudy
        case 8: test = .comparison
        default:
            throw Discrepancy(
                "Use make compare, make desktop-probe, make caret-study, make checkbox-study or make fitted-study."
            )
        }
        let directory = URL(fileURLWithPath: args[1], isDirectory: true)
        func read<T: Decodable>(_ path: String) throws -> T {
            let data = try Data(contentsOf: directory.appendingPathComponent(path))
            return try JSONDecoder().decode(T.self, from: data)
        }
        let summary: UISummary = try read("summary.json")
        let finish = try summary.checkedFinish(
            operatingSystem: args[test == .comparison ? 4 : 3],
            architecture: args[test == .comparison ? 5 : 4])
        let manifest: [UIManifest] = try read("attachments/manifest.json")
        let attachment = try UIManifest.file(from: manifest, for: test)
        if test == .fittedStudy {
            let hidden: [LocalFitted] = try read("fitted.json")
            try compareFittedButtons(hidden, read("attachments/" + attachment))
            print("Xcode runtime warnings: \(summary.runtimeWarnings.map { String($0.count) } ?? "unknown").")
            print(
                "FITTED  \(FittedGroup.all.count) panels and \(hidden.count) clicks matched, "
                    + "including all actions and states during and after delivery.")
            print("This separate study creates no paired report.")
            return
        }
        if test == .checkboxStudy {
            let counts = try compareCheckboxes(
                read("checkboxes.json"), read("attachments/" + attachment))
            print("Xcode runtime warnings: \(summary.runtimeWarnings.map { String($0.count) } ?? "unknown").")
            print(
                "CHECKBOXES  \(counts.matches) accepted matches, \(counts.misses) wrong acceptances, "
                    + "\(counts.prevented) misses caught, \(counts.extraRefusals) matching clicks refused.")
            try counts.requireEvidence()
            print("This separate study creates no paired report.")
            return
        }
        if test == .caretStudy {
            print("Xcode runtime warnings: \(summary.runtimeWarnings.map { String($0.count) } ?? "unknown").")
            try describeStudy(read("placements.json"), read("attachments/" + attachment))
            print("This separate study creates no paired report.")
            return
        }
        let visible: [Run] = try read("attachments/" + attachment)
        if test == .desktopProbe {
            try validateDesktopProbe(visible)
            print("DESKTOP  Clicks, typing, Delete, Tab, Shift-Tab and Return matched the task form.")
            print("Xcode runtime warnings: \(summary.runtimeWarnings.map { String($0.count) } ?? "unknown").")
            print("This checks the runner only. No paired report was created.")
            return
        }
        let hidden: [Run] = try read("hidden.json")
        let proof: Proof
        do {
            proof = try Proof(hidden: hidden, visible: visible)
        } catch {
            for line in comparisonDiagnostics(hidden, lane: .hidden)
                + comparisonDiagnostics(visible, lane: .visible)
            {
                print(line)
            }
            // The original exception remains authoritative. Never produce a
            // paired proof on this path or substitute anything into either export.
            do {
                let saved = URL(fileURLWithPath: "Verification/Evidence/macos-27.2.1-xcode-27.2.json")
                let decoder = JSONDecoder()
                decoder.dateDecodingStrategy = .iso8601
                let archived = try decoder.decode(Report.self, from: Data(contentsOf: saved)).proof
                try archived.replay(hidden: hidden)
                try archived.verifyCenterOrder(read("center-order.json"))
                let prior = try archived.visibleRuns()
                guard prior.map(\.fault) == visible.map(\.fault) else {
                    throw Discrepancy("Inconsistent case order.")
                }
                let encoder = JSONEncoder()
                encoder.outputFormatting = [.sortedKeys]
                func fields(_ run: Run) throws -> [String: Data] {
                    let value = try JSONSerialization.jsonObject(with: encoder.encode(run))
                    guard let map = value as? [String: Any] else { throw Discrepancy("Invalid export.") }
                    return try map.filter { $0.key != "fault" && $0.key != "checks" }
                        .mapValues {
                            try JSONSerialization.data(
                                withJSONObject: $0, options: [.sortedKeys, .fragmentsAllowed])
                        }
                }
                var mismatches = 0
                var affected = 0
                for (old, new) in zip(prior, visible) {
                    let a = try fields(old)
                    let b = try fields(new)
                    let keys = Set(a.keys).union(b.keys).filter { a[$0] != b[$0] }.sorted()
                    if !keys.isEmpty {
                        print("EXTRA  \(old.fault.rawValue) \(keys.joined(separator: ","))")
                        mismatches += keys.count
                        affected += 1
                    }
                }
                print(
                    "EXTRA  Archived visible reference fields changed=\(mismatches) across=\(affected) of=\(visible.count)"
                )
            } catch {
                print("EXTRA  Incomplete review.")
            }
            throw error
        }
        let center: Run = try read("center-order.json")
        try proof.verifyCenterOrder(center)
        let report = Report(
            schema: 3, date: finish, revision: args[2], cleanCheckout: args[3] == "clean",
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
        guard probes == ProbeCounts(fields: 21, hidden: 6488, visible: 6382, center: 251, unchangedSwaps: 23)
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
