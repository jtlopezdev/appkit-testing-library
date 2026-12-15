import CoreGraphics

func validateFittedPresses(_ hidden: [LocalFitted]) throws {
    try validateFittedButtons(hidden, visible: nil)
}

func compareFittedButtons(_ hidden: [LocalFitted], _ visible: [VisibleFitted]) throws {
    try validateFittedButtons(hidden, visible: visible)
}

private func validateFittedButtons(_ hidden: [LocalFitted], visible: [VisibleFitted]?) throws {
    let count = FittedGroup.all.count * FittedGroup.steps.count
    guard hidden.count == count, visible == nil || visible?.count == count else {
        throw Discrepancy("Expected \(count) fitted control observations per driver.")
    }

    var index = 0
    for group in FittedGroup.all {
        let first = hidden[index].result
        try group.checkLayout(first)
        var actions = Array(repeating: 0, count: FittedGroup.titles.count)
        var expected = actions
        for (step, row) in FittedGroup.steps.enumerated() {
            let before = expected[row]
            actions[row] += 1
            // Independent of both drivers. The whole radio group changes
            // selection. Other buttons change state on every activation.
            expected = actions.indices.map { i in
                if group.kind == .radio { return i == row ? 1 : 0 }
                return actions[i] % 2
            }
            let local = hidden[index]
            let result = local.result
            let id = group.identifier(row)
            let context = "\(id), step \(step + 1)"
            func check(_ control: FittedControl, lane: Lane) throws {
                func value(_ state: Int) -> FittedValue {
                    if group.kind != .push { return .string(String(state)) }
                    return lane == .hidden ? .missing : .string("")
                }
                guard control.id == id, control.name == FittedGroup.titles[row],
                    control.before == value(before), control.after == value(expected[row])
                else { throw Discrepancy("Unexpected \(lane) control or value for \(context).") }
            }

            try check(local.control, lane: .hidden)
            guard result.recipient == row, result.actions == actions,
                result.duringAction == expected, result.states == expected
            else { throw Discrepancy("Incorrect action, selection or state for \(context).") }
            guard result.frames == first.frames, result.accessibilityFrames == first.accessibilityFrames,
                local.frame == first.frames[row]
            else { throw Discrepancy("Inconsistent fitted layout for \(context).") }

            if let click = visible?[index] {
                try check(click.control, lane: .visible)
                let input = click.receipt
                // A click on the indicator can be far from the midpoint.
                // Require an interior point and the same native evidence.
                func inside(_ rect: CGRect) -> Bool {
                    input.down.x > rect.minX && input.down.x < rect.maxX
                        && input.down.y > rect.minY && input.down.y < rect.maxY
                }
                guard input.ready, input.singleClick, input.downs == step + 1, input.ups == step + 1,
                    input.down == input.up, inside(local.frame), inside(click.frame),
                    click.frame == first.accessibilityFrames[row], input.button == result
                else { throw Discrepancy("Inconsistent visible input or result for \(context).") }
            }
            index += 1
        }
    }
}

extension FittedGroup {
    fileprivate func checkLayout(_ state: FittedResult) throws {
        func valid(_ frame: CGRect) -> Bool {
            frame.origin.x.isFinite && frame.origin.y.isFinite && frame.size.width > 0
                && frame.size.height > 0 && frame.maxX.isFinite && frame.maxY.isFinite
        }
        guard state.frames.count == Self.titles.count, state.accessibilityFrames.count == Self.titles.count
        else { throw Discrepancy("Missing fitted control in \(id).") }
        for i in Self.titles.indices {
            let frame = state.frames[i]
            guard valid(frame), frame.origin == origin(i), frame.maxX < 480,
                frame.maxY < origin(i + 1).y, valid(state.accessibilityFrames[i])
            else { throw Discrepancy("Invalid fitted frame for \(identifier(i)).") }
        }
    }
}
