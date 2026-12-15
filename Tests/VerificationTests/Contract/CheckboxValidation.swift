import CoreGraphics

struct CheckboxCounts {
    var matches = 0
    private var mismatches = [String]()
    var misses: Int { mismatches.count }
    var prevented = 0
    var extraRefusals = 0
    var missingControls = [String]()

    mutating func record(_ id: String, accepted: Bool, clicked: Bool) {
        switch (accepted, clicked) {
        case (true, true): matches += 1
        case (true, false): mismatches.append(id)
        case (false, false): prevented += 1
        case (false, true): extraRefusals += 1
        }
    }

    func requireEvidence() throws {
        guard missingControls.isEmpty else {
            throw Discrepancy("Missing expected success or refusal in \(missingControls).")
        }
        guard mismatches.isEmpty else {
            throw Discrepancy("Accepted presses disagreed with clicks in \(mismatches).")
        }
    }
}

extension CheckboxGroup {
    func matchesClick(_ point: CGPoint, row: Int) -> Bool {
        let box = frame(row)
        if !paired {
            return abs(point.x - box.midX) <= 0.5 && abs(point.y - box.midY) <= 0.5
        }
        // Each pair must demonstrate the displacement. Keep these expected
        // positions independent of the hit tests and the action result.
        let near = box.midX.rounded()
        let far = near + (near < box.midX ? 1 : -1)
        return point.y == box.midY && point.x == (row < widths.count / 2 ? near : far)
    }

    func matchesOverlay(_ reading: CheckboxReading, row: Int) -> Bool {
        reading.overlay == overlay(row) && reading.overlayDowns == 0 && reading.overlayUps == 0
    }

    func validate(_ local: LocalCheckbox, row: Int) throws {
        let plain = local.ordinary
        let checked = local.strict
        let accessible = plain.accessibilityFrame
        let id = identifier(row)
        guard plain.id == id, checked.id == id, plain.frame == frame(row), checked.frame == plain.frame,
            accessible.size.width > 0, accessible.size.height > 0,
            accessible.origin.x.isFinite, accessible.origin.y.isFinite,
            accessible.size.width.isFinite, accessible.size.height.isFinite,
            checked.accessibilityFrame == accessible,
            matchesOverlay(plain, row: row), matchesOverlay(checked, row: row),
            plain.state == 1, plain.actions == 1,
            local.centerHit == local.accepted, checked.state == (local.accepted ? 1 : 0),
            checked.actions == checked.state
        else { throw Discrepancy("Invalid quiet checkbox result for \(id).") }
    }
}

func compareCheckboxes(_ hidden: [LocalCheckbox], _ visible: [VisibleCheckbox]) throws -> CheckboxCounts {
    let total = CheckboxGroup.all.reduce(0) { $0 + $1.widths.count }
    guard hidden.count == total, visible.count == total else {
        throw Discrepancy("Expected \(total) checkbox observations from each driver.")
    }
    var counts = CheckboxCounts()
    var index = 0
    for group in CheckboxGroup.all {
        for row in group.widths.indices {
            let local = hidden[index]
            let external = visible[index]
            try group.validate(local, row: row)
            let id = group.identifier(row)
            let input = external.receipt
            let box = input.button
            let frame = group.frame(row)
            guard external.id == id, box.id == id, external.title == group.title,
                box.frame == frame, box.accessibilityFrame == external.frame,
                group.matchesOverlay(box, row: row),
                external.frame == local.strict.accessibilityFrame,
                external.frame.contains(input.down),
                input.downs == row + 1, input.ups == row + 1, input.singleClick, input.ready,
                input.up == input.down, group.matchesClick(input.down, row: row),
                external.before == "0", external.after == String(box.state),
                box.state == 0 || box.state == 1, box.actions == box.state
            else { throw Discrepancy("Invalid visible checkbox result for \(id).") }
            let clicked = box.state == 1
            counts.record(id, accepted: local.accepted, clicked: clicked)
            // Check both ends of each width series, including both halves
            // of an overlay experiment. A blanket refusal cannot pass.
            let length = group.paired ? group.widths.count / 2 : group.widths.count
            if row % length == 0 && !(local.accepted && clicked)
                || row % length == length - 1 && (local.accepted || clicked)
            {
                counts.missingControls.append(id)
            }
            index += 1
        }
    }
    return counts
}
