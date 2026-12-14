/// A separate local observation. Never populate the external driver's pixel fields.
struct ArchiveSample: Codable, Equatable {
    let fault: Fault
    let step: String
    let fill: String
}

struct ArchiveDrawingResult: Codable {
    let appearance: String
    let samples: [ArchiveSample]

    func verify(against proof: Proof, requested: String) throws {
        guard !requested.isEmpty, appearance == requested else {
            throw Discrepancy("Expected \(requested) drawing, found \(appearance).")
        }
        let stages = ["initial", "outside", "click", "inside"]
        let recorded = proof.scenarios.filter { $0.workflow == .archive }
        guard recorded.map(\.fault) == Fault.allCases.filter({ $0.workflow == .archive }),
            samples.count == stages.count * recorded.count
        else { throw Discrepancy("Incomplete archive drawing comparison.") }
        for (i, scenario) in recorded.enumerated() {
            guard let colors = scenario.visibleFill, colors.count == stages.count else {
                throw Discrepancy("Missing visible colors for \(scenario.fault.rawValue).")
            }
            for (j, stage) in stages.enumerated() {
                let sample = samples[i * stages.count + j]
                let expected = ArchiveSample(fault: scenario.fault, step: stage, fill: colors[j])
                guard sample == expected else {
                    throw Discrepancy("\(appearance) drawing expected \(expected), found \(sample).")
                }
            }
        }
    }
}
