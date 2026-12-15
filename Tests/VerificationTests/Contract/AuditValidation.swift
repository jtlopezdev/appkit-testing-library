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
