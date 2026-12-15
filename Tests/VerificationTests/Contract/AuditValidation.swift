extension ArchiveAudit {
    func validate(_ runs: [Run]) throws {
        try checkControls()
        let cases = Fault.allCases.filter { $0.workflow == .archive }
        let archives = runs.filter { $0.fault.workflow == .archive }
        guard archives.map(\.fault) == cases, readings.count == 2 * cases.count else {
            throw Discrepancy("Incomplete Archive audit.")
        }
        for (index, actual) in archives.enumerated() {
            let reference = expectedArchive(actual.fault)
            for (step, name) in ["names.initial", "names.after"].enumerated() {
                let reading = readings[2 * index + step]
                // Match the seeded button even when the defect has a known identifier.
                // Keep the separate, measured Touch Bar scope in both records.
                for issue in reading.issues where issue.kind == .button {
                    var sample = issue
                    sample.identifier = ""
                    guard sample == anonymous.first else {
                        throw Discrepancy("Unexpected Archive button or window scope.")
                    }
                }
                let ids = try WindowAudit(reading.issues).buttons(comparedWith: blank)
                let observed = Check(name, ids)
                guard reading.fault == actual.fault,
                    actual.checks.filter({ $0.key == name }) == [observed],
                    reference.checks.contains(observed)
                else {
                    throw Discrepancy("Inconsistent Archive audit for \(actual.fault.rawValue) / \(name).")
                }
            }
        }
    }
}
