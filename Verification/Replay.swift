import Foundation

@main
enum Replay {
    static func main() {
        do {
            var paths = CommandLine.arguments.dropFirst()
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            let pair = paths.first == "--pair"
            let acrossOS = paths.first == "--across-os"
            if acrossOS {
                guard paths.count == 7 else { throw Discrepancy("Expected four reports for --across-os.") }
                paths.removeFirst()
            } else if pair {
                guard paths.count == 5 else { throw Discrepancy("Expected two reports for --pair.") }
                paths.removeFirst()
            }
            var compared: [Report] = []
            var drawing: (requested: String, result: ArchiveDrawingResult)?
            if !pair && !acrossOS && paths.first == "--drawing" {
                guard paths.count >= 6 else { throw Discrepancy("Use make drawing with a saved report.") }
                paths.removeFirst()
                let name = paths.removeFirst()
                let data = try Data(contentsOf: URL(fileURLWithPath: paths.removeFirst()))
                drawing = (name, try decoder.decode(ArchiveDrawingResult.self, from: data))
            }
            guard paths.count >= 3 else {
                throw Discrepancy("Use make replay with at least one saved comparison.")
            }
            let fresh = try Data(contentsOf: URL(fileURLWithPath: paths.removeFirst()))
            let center = try Data(contentsOf: URL(fileURLWithPath: paths.removeFirst()))
            let order = try decoder.decode(Run.self, from: center)
            let hidden = try decoder.decode([Run].self, from: fresh)
            for path in paths {
                let data = try Data(contentsOf: URL(fileURLWithPath: path))
                let report = try decoder.decode(Report.self, from: data)
                try report.requireProvenance()
                try report.proof.replay(hidden: hidden)
                try report.proof.verifyCenterOrder(order)
                if pair || acrossOS { compared.append(report) }
                print("CARET  A fresh order matched the saved Note click with zero mouse-downs.")
                if let drawing {
                    try drawing.result.verify(against: report.proof, requested: drawing.requested)
                    print(
                        "DRAWING  \(drawing.requested) matched \(drawing.result.samples.count) saved fill classifications."
                    )
                }
                print(try report.proof.singleResultReview())
                print(report.warningNotice)
                print(try report.proof.historySummary())
                let version = report.xcode.replacingOccurrences(of: "\n", with: " ")
                print(
                    "REPLAY  \(report.proof.observationsPerDriver) fresh hidden observations matched the recorded visible run."
                )
                print(
                    "Recorded on \(report.operatingSystem) \(report.architecture), \(version), revision \(report.revision)."
                )
                print(
                    "Verified Clear, Undo, shortcuts, arrow flags, center editing, Select All routing, popup, stepper and segment boundaries. Replay did not launch a visible app."
                )
            }
            if pair {
                try compared[1].requireRepeat(of: compared[0])
                print("REPEAT  All ordered steps and separate probes match in both reports.")
            } else if acrossOS {
                try Report.requireDifferentRuntimes(compared)
                print(
                    "RUNTIMES  Both pairs agree across two recorded macOS majors with the same build tools.")
            }
        } catch {
            // Preserve print order when a build log combines stdout and stderr.
            fflush(nil)
            FileHandle.standardError.write(Data("Offline comparison failed. \(error)\n".utf8))
            exit(1)
        }
    }
}
