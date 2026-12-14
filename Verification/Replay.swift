import Foundation

@main
enum Replay {
    static func main() {
        do {
            let paths = CommandLine.arguments.dropFirst()
            guard paths.count >= 2, let first = paths.first else {
                throw Discrepancy("Use make replay with at least one saved comparison.")
            }
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            let fresh = try Data(contentsOf: URL(fileURLWithPath: first))
            let hidden = try decoder.decode([Run].self, from: fresh)
            for path in paths.dropFirst() {
                let data = try Data(contentsOf: URL(fileURLWithPath: path))
                let report = try decoder.decode(Report.self, from: data)
                try report.requireProvenance()
                try report.proof.replay(hidden: hidden)
                print(try report.proof.singleResultReview())
                print(report.warningNotice)
                let version = report.xcode.replacingOccurrences(of: "\n", with: " ")
                print(
                    "REPLAY  \(report.proof.observationsPerDriver) fresh hidden observations matched the recorded visible run."
                )
                print(
                    "Recorded on \(report.operatingSystem) \(report.architecture), \(version), revision \(report.revision)."
                )
                print(
                    "Verified Clear, Undo, shortcuts, arrow flags, prefilled text, popup, stepper and segment boundaries. Replay did not launch a visible app."
                )
            }
        } catch {
            FileHandle.standardError.write(Data("Offline comparison failed. \(error)\n".utf8))
            exit(1)
        }
    }
}
