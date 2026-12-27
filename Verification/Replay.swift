import Foundation

@main
enum Replay {
    enum Mode: String {
        case pair = "--pair"
        case acrossOS = "--across-os"
        case compatibility = "--compatibility"
        case matrix = "--matrix"
        case drawing = "--drawing"
    }

    // A custom comparison can name a new revision. Require a real local commit
    // even if the binary is called directly. replay.sh also verifies the files.
    private static func requireCommit(_ revision: String) throws {
        let git = Process()
        git.executableURL = URL(fileURLWithPath: "/usr/bin/git")
        git.arguments = ["cat-file", "-e", revision + "^{commit}"]
        git.standardError = FileHandle.nullDevice
        try git.run()
        git.waitUntilExit()
        guard git.terminationStatus == 0 else {
            throw Discrepancy("Compatibility requires the recorded Git commit locally.")
        }
    }

    static func main() {
        do {
            var paths = CommandLine.arguments.dropFirst()
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            let mode = paths.first.flatMap(Mode.init(rawValue:))
            if mode != nil { paths.removeFirst() }
            var compared: [Report] = []
            var samples: [CompatibilitySample] = []
            var drawing: (requested: String, result: ArchiveDrawingResult)?
            switch mode {
            case .matrix:
                guard paths.count == 2 + 12 else {
                    throw Discrepancy("Expected twelve reports for --matrix.")
                }
            case .acrossOS, .compatibility:
                guard paths.count == 2 + 4 else {
                    throw Discrepancy("Expected four reports for this comparison.")
                }
            case .pair:
                guard paths.count == 2 + 2 else { throw Discrepancy("Expected two reports for --pair.") }
            case .drawing:
                guard paths.count >= 5 else { throw Discrepancy("Use make drawing with a saved report.") }
                let name = paths.removeFirst()
                let data = try Data(contentsOf: URL(fileURLWithPath: paths.removeFirst()))
                drawing = (name, try decoder.decode(ArchiveDrawingResult.self, from: data))
            case nil: break
            }
            guard paths.count >= 3 else {
                throw Discrepancy("Use make replay with at least one saved comparison.")
            }
            let fresh = try Data(contentsOf: URL(fileURLWithPath: paths.removeFirst()))
            let alternate = try Data(contentsOf: URL(fileURLWithPath: paths.removeFirst()))
            let probes = try decoder.decode(AlternateInputs.self, from: alternate)
            let hidden = try decoder.decode([Run].self, from: fresh)
            for (index, path) in paths.enumerated() {
                let data = try Data(contentsOf: URL(fileURLWithPath: path))
                let report = try decoder.decode(Report.self, from: data)
                if mode == .compatibility || mode == .matrix {
                    samples.append(try CompatibilitySample(report, hidden: hidden))
                } else {
                    try report.replayCurrent(hidden: hidden)
                }
                try probes.verify(against: report.proof)
                if index == 0 {
                    print("Fresh hidden versus the first saved visible run, shared observations only")
                    for row in try faultCounts(hidden: hidden, visible: report.proof.visibleRuns()) {
                        print(row)
                    }
                }
                if mode == .pair || mode == .acrossOS { compared.append(report) }
                print("CARET  A fresh order matched the saved Note click with zero mouse-downs.")
                print(
                    "WINDOW  Command-K, Command-Left and Command-A interceptions matched. Sender skipped the click."
                )
                print(
                    "LAYERS  Pending display predicted both saved indicator colors. Forced drawing missed one."
                )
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
            switch mode {
            case .matrix:
                for result in try CompatibilitySample.matrix(samples) { print(result) }
            case .compatibility:
                let result = try CompatibilitySample.compare(samples)
                try requireCommit(result.revision)
                print(result)
            case .pair:
                try compared[1].requireRepeat(of: compared[0])
                print("REPEAT  All ordered steps and separate probes match in both reports.")
            case .acrossOS:
                try Report.requireDifferentRuntimes(compared)
                print(
                    "RUNTIMES  Both pairs agree across two recorded macOS majors with the same build tools.")
            case .drawing, nil: break
            }
        } catch {
            // Preserve print order when a build log combines stdout and stderr.
            fflush(nil)
            FileHandle.standardError.write(Data("Offline comparison failed. \(error)\n".utf8))
            exit(1)
        }
    }
}
