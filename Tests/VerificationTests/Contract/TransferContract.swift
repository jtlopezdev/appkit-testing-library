// A row number identifies a position. The mounted title and final destination
// are separate observations, even when two folders have the same title.
func expectedTransfer(_ fault: Fault) -> Run {
    var run = Run(fault: fault)
    run.record("transfer.ready", "Not queued")
    run.record("documents.count", "1")
    run.record("folders.count", "1")
    run.record("queue.count", "1")
    run.record("documents.rows", "20")

    func rows(_ step: String, _ indexes: [Int]) {
        let positions = indexes.map(String.init).joined(separator: ",")
        let names = indexes.map { row in
            "Document \(row == 9 && fault == .wrongDocumentLabel ? 90 : row)"
        }
        let feedback = fault == .staleBatchCount ? 1 : indexes.count
        run.record(step + ".selection", positions)
        run.record(step + ".names", names.joined(separator: ", "))
        run.record(step + ".feedback", "\(feedback) selected")
    }
    rows("initial", [0])
    let singles = fault == .unlockedRow ? [1, 2, 3, 4, 5, 6, 7] : [1, 3, 4, 5, 6, 7, 8]
    for (step, index) in singles.enumerated() { rows("down\(step + 1)", [index]) }
    let pair: [Int]
    switch fault {
    case .singleSelection:
        pair = [9]
        rows("extend", [9])
        rows("extendAgain", [10])
    case .unlockedRow:
        pair = [7, 8]
        rows("extend", [7, 8])
        rows("extendAgain", [7, 8, 9])
    default:
        pair = [8, 9]
        rows("extend", [8, 9])
        rows("extendAgain", [8, 9, 10])
    }
    rows("contract", pair)
    let collapsed = "Work, Drafts"
    let names = fault == .blockedExpansion ? collapsed : "Work, Drafts, Notes, Drafts"
    run.record("folders.initial", collapsed)
    run.record("folders.initialSelection", "0")
    run.record("folders.initialPath", "Work")
    run.record("folders.expanded", names)
    run.record("folders.expandedSelection", "0")
    run.record("folders.expandedPath", "Work")
    run.record("folders.chosen", names)
    run.record("folders.chosenSelection", "1")
    run.record("folders.chosenPath", fault == .blockedExpansion ? "Drafts" : "Work/Drafts")
    let selected = pair.map(String.init).joined(separator: ",")
    let documents =
        switch fault {
        case .queuedFirstOnly: "J7"
        case .unlockedRow: "V4,J7"
        case .singleSelection: "M9"
        default: "J7,M9"
        }
    let destination = fault == .blockedExpansion || fault == .wrongFolder ? "Drafts" : "Work/Drafts"
    let batch = fault == .doubleQueue ? 2 : 1
    run.record("documents.beforeQueue", selected)
    run.record("queue.before", "Not queued")
    run.record("queue.outcome", "Queued \(batch) | \(documents) | \(destination)")
    run.record("documents.afterQueue", selected)
    return run
}
