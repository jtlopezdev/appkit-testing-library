/// Only after Proof rejects the exports. Bound output by the specification.
/// Never echo the driver's values or keys, even when its shape is invalid.
func comparisonDiagnostics(_ runs: [Run], lane: Lane, stepper: StepperContract = .original) -> [String] {
    let prefix = "DIAGNOSTIC  \(lane.rawValue)"
    let groups = Dictionary(grouping: runs, by: \.fault)
    var lines: [String] = []
    if runs.map(\.fault) != Fault.allCases {
        let missing = Fault.allCases.filter { groups[$0] == nil }
        let repeated = Fault.allCases.filter { (groups[$0]?.count ?? 0) > 1 }
        lines.append(
            "\(prefix) invalid scenario order missing=\(missing.map(\.rawValue).joined(separator: ",")) "
                + "repeated=\(repeated.map(\.rawValue).joined(separator: ","))")
    }

    var main = 0
    var scenarios = 0
    var malformed = 0
    var native = 0
    var complete: [Fault: [Check]] = [:]
    for fault in Fault.allCases {
        guard let group = groups[fault], group.count == 1, let run = group.first else { continue }
        func inspect(_ name: String, _ actual: [Check], _ reference: [Check]) -> (count: Int, malformed: Bool)
        {
            let different = reference.indices.filter { $0 >= actual.count || actual[$0] != reference[$0] }
            let extra = max(0, actual.count - reference.count)
            let badShape = !reference.elementsEqual(actual) { $0.key.utf8.elementsEqual($1.key.utf8) }
            if !different.isEmpty || extra > 0 {
                let shape = badShape ? " malformed expected=\(reference.count) observed=\(actual.count)" : ""
                let keys = different.map { reference[$0].key }.joined(separator: ",")
                lines.append("\(prefix) \(fault.rawValue) \(name)\(shape) \(keys)")
            }
            return (different.count + extra, badShape)
        }
        let result = inspect("main", run.checks, expected(fault).checks)
        main += result.count
        if result.count > 0 { scenarios += 1 }
        if result.malformed { malformed += 1 } else { complete[fault] = run.checks }
        if fault == .scheduleHealthy {
            native +=
                inspect("native", run.nativeControls ?? [], expectedNativeControls(lane, stepper: stepper))
                .count
        } else if run.nativeControls != nil {
            lines.append("\(prefix) \(fault.rawValue) unexpected native probe")
            native += 1
        }
    }

    // Some deliberate faults stop early. Compare only the reached prefix,
    // and require both observed traces to have unambiguous shapes.
    var indistinguishable = 0
    var unassessed = 0
    for fault in Fault.allCases where fault != fault.workflow.baseline {
        guard let checks = complete[fault], let healthy = complete[fault.workflow.baseline] else {
            unassessed += 1
            continue
        }
        if healthy.starts(with: checks) {
            indistinguishable += 1
            lines.append("\(prefix) indistinguishable \(fault.rawValue)")
        }
    }
    lines.append(
        "\(prefix) main=\(main) scenarios=\(scenarios) malformed=\(malformed) native=\(native) "
            + "indistinguishable=\(indistinguishable) unassessed=\(unassessed)")
    return lines
}
