import Foundation

/// A challenge changes one observable at a time. Identical adjacent items
/// can change places without changing the decoded run. Count those separately.
struct ProbeCounts: Equatable {
    var fields = 0
    var hidden = 0
    var visible = 0
    var center = 0
    var unchangedSwaps = 0

    var rejected: Int { hidden + visible + center }
}

private typealias Object = [String: Any]

/// Exercise the same validator used for collection. Walk the encoded records
/// to include optional fields and ordered entries without writing test files.
/// A change must still decode. A JSON error is never a successful rejection.
func challengeProbes(
    hidden: [Run], visible: [Run], center: Run, exhaustive: Bool, stepper: StepperContract = .original
) throws -> ProbeCounts {
    let proof = try Proof(hidden: hidden, visible: visible, stepper: stepper)
    try proof.verifyCenterOrder(center)
    let encoder = JSONEncoder()
    let decoder = JSONDecoder()

    func encoded(_ run: Run) throws -> Object {
        guard let object = try JSONSerialization.jsonObject(with: encoder.encode(run)) as? Object else {
            throw Discrepancy("Expected a run object for \(run.fault).")
        }
        return object
    }

    let local = try hidden.map(encoded)
    let external = try visible.map(encoded)
    var examples: Object = [:]
    for record in local + external {
        for (key, value) in record where key != "checks" && key != "fault" {
            examples[key] = value
        }
    }
    var counts = ProbeCounts(fields: examples.count)

    func check(
        _ original: Run, record: Object, key: String, value: Any?, change: String, path: String,
        context: String, verify: (Run) throws -> Void
    ) throws -> Int {
        var copy = record
        copy[key] = value
        let run = try decoder.decode(Run.self, from: JSONSerialization.data(withJSONObject: copy))
        if run == original {
            guard change == "swap" else { throw Discrepancy("No change for \(context) \(change) \(path).") }
            counts.unchangedSwaps += 1
            return 0
        }
        do {
            try verify(run)
        } catch let error as Discrepancy {
            guard error.description.hasPrefix(context) else { throw error }
            return 1
        }
        throw Discrepancy("Accepted \(context) \(change) at \(path).")
    }

    for (lane, objects, source) in [(Lane.hidden, local, hidden), (Lane.visible, external, visible)] {
        var changed = source
        var rejected = 0
        for (index, record) in objects.enumerated()
        where exhaustive || source[index].fault == .shortcutsHealthy {
            let original = source[index]
            let context = "\(lane) / \(original.fault.rawValue) "
            for field in examples.keys.sorted() {
                func offer(_ value: Any?, _ change: String, _ path: String) throws {
                    rejected += try check(
                        original, record: record, key: field, value: value, change: change, path: path,
                        context: context
                    ) { replacement in
                        changed[index] = replacement
                        defer { changed[index] = original }
                        try validate(changed, lane: lane, stepper: stepper)
                    }
                }
                if let supplied = record[field] {
                    try offer(nil, "omit", field)
                    try perturb(supplied, path: field, send: offer)
                } else {
                    try offer(examples[field], "insert", field)
                }
            }
        }
        try validate(changed, lane: lane, stepper: stepper)
        if lane == .hidden { counts.hidden = rejected } else { counts.visible = rejected }
    }

    let order = try encoded(center)
    for (field, value) in order where field != "fault" {
        try perturb(value, path: field) { replacement, change, path in
            let rejected = try check(
                center, record: order, key: field, value: replacement, change: change, path: path,
                context: "The independent center caret order ", verify: proof.verifyCenterOrder)
            counts.center += rejected
        }
    }
    guard try Proof(hidden: hidden, visible: visible, stepper: stepper) == proof else {
        throw Discrepancy("The probe challenge changed its input.")
    }
    try proof.verifyCenterOrder(center)
    return counts
}

private func perturb(
    _ value: Any, path: String, send: (Any?, String, String) throws -> Void
) throws {
    switch value {
    case let fields as Object:
        if fields["key"] != nil, fields["value"] == nil {
            var filled = fields
            filled["value"] = "?"
            try send(filled, "fill", path + ".value")
        }
        if fields["effect"] != nil, fields["answer"] == nil {
            var filled = fields
            filled["answer"] = false
            try send(filled, "fill", path + ".answer")
        }
        for (key, item) in fields {
            let next = path + "." + key
            switch key {
            case "answer", "effect", "value", "route", "mouseDowns", "result", "selection", "opened",
                "openMouseDowns", "clearMouseDowns":
                var missing = fields
                missing[key] = nil
                try send(missing, "omit", next)
            default: break
            }
            try perturb(item, path: next) { replacement, change, location in
                var copy = fields
                copy[key] = replacement
                try send(copy, change, location)
            }
        }
    case let items as [Any]:
        for (index, item) in items.enumerated() {
            let next = path + "[\(index)]"
            var changed = items
            changed.remove(at: index)
            try send(changed, "omit", next)
            changed = items
            changed.insert(item, at: index)
            try send(changed, "repeat", next)
            if index > 0 {
                changed = items
                changed.swapAt(index - 1, index)
                try send(changed, "swap", next)
            }
            try perturb(item, path: next) { replacement, change, location in
                guard let replacement else { throw Discrepancy("Missing value for \(location).") }
                var copy = items
                copy[index] = replacement
                try send(copy, change, location)
            }
        }
    case let text as String:
        if path.hasSuffix(".mode") {
            try send(text == "textKit2" ? "textKit1" : "textKit2", "switch editor", path)
        } else {
            try send(text + "?", "change", path)
        }
    case let bit as Bool:
        try send(!bit, "invert", path)
    default:
        throw Discrepancy("Unhandled probe value at \(path).")
    }
}
