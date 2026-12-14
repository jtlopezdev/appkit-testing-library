// A real field editor first gets an invalid value, then the user corrects it.
// A premature commit changes which field receives every subsequent edit.
func expectedOrder(_ fault: Fault) -> Run {
    var run = Run(fault: fault)
    let premature = fault == .acceptedZero
    let warning = "Enter a positive quantity"
    let rejected = premature ? "Accepted 0" : (fault == .silentRejection ? "Ready" : warning)
    let firstCommit = premature ? "Committed 1 | 0" : "No quantity"
    let quantity = premature ? "0" : "12"
    let reference = premature ? "12" : "draft"
    let committed = fault == .missedCommit ? "No quantity" : (premature ? firstCommit : "Committed 1 | 12")
    let validation = fault == .staleValidation ? warning : (premature ? "Accepted 0" : "Accepted 12")
    let review: String
    let result: String
    switch fault {
    case .acceptedZero, .missedCommit:
        review = "Not reviewed"
        result = "Not ready"
    case .reviewedOldReference:
        review = "Review 1 | 12 | draft"
        result = "Confirmed 1 | 12 | draft"
    default:
        review = "Review 1 | 12 | ok"
        switch fault {
        case .wrongQuantity: result = "Confirmed 1 | 1 | ok"
        case .doubleOrder: result = "Confirmed 2 | 12 | ok"
        default: result = "Confirmed 1 | 12 | ok"
        }
    }

    run.record("order.ready", "Pending")
    run.record("quantity.count", "1")
    run.record("reference.count", "1")
    run.record("confirm.count", "1")
    run.record("initial.quantity", "")
    run.record("initial.reference", "draft")
    run.record("initial.note", "seed")
    run.record("initial.validation", "Ready")
    run.record("initial.commit", "No quantity")
    run.record("initial.review", "Not reviewed")
    run.record("zero.quantity", "0")
    run.record("zero.edits", "1/0/0")
    run.record("zero.commit", "No quantity")
    run.record("rejected.quantity", "0")
    run.record("rejected.validation", rejected)
    run.record("rejected.commit", firstCommit)
    run.record("cleared.quantity", premature ? "0" : "")
    run.record("cleared.reference", premature ? "" : "draft")
    run.record("cleared.edits", premature ? "1/1/0" : "2/0/0")
    run.record("corrected.quantity", quantity)
    run.record("corrected.reference", reference)
    run.record("corrected.edits", premature ? "1/3/0" : "4/0/0")
    run.record("corrected.commit", firstCommit)
    run.record("tab.validation", validation)
    run.record("tab.commit", committed)
    run.record("tab.reference", reference)
    run.record("typed.quantity", quantity)
    run.record("typed.reference", premature ? "12" : "ok")
    run.record("typed.note", premature ? "ok" : "seed")
    run.record("typed.edits", premature ? "1/3/2" : "4/2/0")
    run.record("typed.review", "Not reviewed")
    run.record("return.review", review)
    run.record("return.reference", premature ? "12" : "ok")
    run.record("return.result", "Pending")
    run.record("confirm.result", result)
    run.record("confirm.commit", committed)
    run.record("confirm.review", review)
    run.record("append.before", "seed")
    run.record("append.after", "seedx")
    return run
}

func expectedPrefilledField(_ lane: Lane) -> [Check] {
    [
        Check("before", "seed"),
        Check("after", lane == .hidden ? "x" : "seedx"),
        Check("mouseDowns", lane == .hidden ? "0" : "1"),
    ]
}
// This alternate input is never substituted for the original focus-only
// measurement. The two hidden fixtures must disagree on the following text.
func validateCenterOrder(_ order: Run) throws {
    var reference = expectedOrder(.orderHealthy)
    reference.mouseDowns = "0"
    reference.prefilledField = [
        Check("before", "seed"), Check("after", "seedx"), Check("mouseDowns", "0"),
    ]
    guard order == reference else {
        throw Discrepancy("The independent center caret order changed its workflow, edit or mouse route.")
    }
}

extension Proof {
    /// Compare against the recorded external click, never an inferred edit.
    func verifyCenterOrder(_ order: Run) throws {
        try validateCenterOrder(order)
        guard let actual = order.prefilledField, actual.count == 3,
            let external = try visibleRuns().first(where: { $0.fault == .orderHealthy }),
            external.checks == order.checks, external.mouseDowns == "1",
            external.prefilledField == [actual[0], actual[1], Check("mouseDowns", "1")]
        else {
            throw Discrepancy("The independent center caret order does not match the external click.")
        }
    }
}
