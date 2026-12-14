// A deliberately weaker assertion for explaining the completed proof.
// This analysis never determines whether a fault was caught.
extension Workflow {
    var sampledResult: String {
        switch self {
        case .form: "feedback"
        case .picker: "press.outcome"
        case .settings: "preview.final"
        case .archive: "inside.status"
        case .draft: "draft.saved"
        case .transfer: "queue.outcome"
        case .schedule: "schedule.receipt"
        case .order: "confirm.result"
        case .shortcuts: "click.effect"
        case .directory: "contact.open"
        case .gallery: "compare.comparison"
        case .revision: "revision.receipt"
        case .label: "label.receipt"
        case .estimate: "estimate.receipt"
        case .inventory: "ship.receipt"
        case .history: "history.receipt"
        case .roster: "roster.receipt"
        }
    }
}

extension Proof {
    struct SingleResultReview: CustomStringConvertible {
        var changed: [Fault] = []
        var unchanged: [Fault] = []
        var unreached: [Fault] = []

        var description: String {
            "One sampled result per workflow changed for \(changed.count) faults, stayed the same for "
                + "\(unchanged.count) and was never reached for \(unreached.count)."
        }
    }

    /// Use observed baselines and deltas only. A scenario that stopped at
    /// discovery never observed a later message, even an absent one.
    func singleResultReview() throws -> SingleResultReview {
        var review = SingleResultReview()
        for scenario in scenarios where scenario.fault != scenario.workflow.baseline {
            let key = scenario.workflow.sampledResult
            guard let baseline = baselines.first(where: { $0.workflow == scenario.workflow }),
                let index = baseline.checks.firstIndex(where: { $0.key == key })
            else {
                throw Discrepancy("The recorded \(scenario.workflow) baseline has no \(key) result.")
            }
            if index >= scenario.compared {
                review.unreached.append(scenario.fault)
            } else if scenario.differences.contains(where: { $0.key == key }) {
                review.changed.append(scenario.fault)
            } else {
                review.unchanged.append(scenario.fault)
            }
        }
        return review
    }
}
