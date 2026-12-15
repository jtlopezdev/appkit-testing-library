import CoreGraphics
import Testing

struct FittedValidationTests {
    private typealias Pair = ([LocalFitted], [VisibleFitted])

    // Independent records for two clicks on the same button and changes to
    // the selection elsewhere. No controls or driver code supply the answers.
    private func fixture() -> Pair {
        var local = [LocalFitted]()
        var visible = [VisibleFitted]()
        for group in FittedGroup.all {
            var actions = Array(repeating: 0, count: 12)
            var states = actions
            let frames = (0..<12).map { row in
                CGRect(origin: group.origin(row), size: CGSize(width: 72.5, height: 20))
            }
            let reported = frames.map { $0.insetBy(dx: -1, dy: -1) }
            for (i, row) in FittedGroup.steps.enumerated() {
                let before = String(states[row])
                actions[row] += 1
                if group.kind == .radio { states = Array(repeating: 0, count: 12) }
                states[row] = 1 - states[row]
                let result = FittedResult(
                    recipient: row, actions: actions, duringAction: states, states: states,
                    frames: frames, accessibilityFrames: reported)
                let push = group.kind == .push
                var control = FittedControl(
                    id: group.identifier(row), name: FittedGroup.titles[row],
                    before: push ? .missing : .string(before),
                    after: push ? .missing : .string(String(states[row])))
                local.append(LocalFitted(control: control, frame: frames[row], result: result))
                if push {
                    control.before = .string("")
                    control.after = .string("")
                }
                let point = CGPoint(x: frames[row].midX.rounded(), y: frames[row].midY.rounded())
                let receipt = ButtonReceipt(
                    button: result, down: point, up: point, downs: i + 1, ups: i + 1, singleClick: true,
                    ready: true)
                visible.append(VisibleFitted(control: control, frame: reported[row], receipt: receipt))
            }
        }
        return (local, visible)
    }

    @Test func fixedSequenceChecksEarlierRecipientsToo() throws {
        #expect(FittedGroup.all.count == 32)
        #expect(Set(FittedGroup.all.map(\.id)).count == 32)
        #expect(FittedGroup.steps == Array(0..<12) + [0, 5, 11, 0])
        let (local, visible) = fixture()
        try validateFittedPresses(local)
        try compareFittedButtons(local, visible)
        #expect(throws: Discrepancy.self) { try validateFittedPresses(Array(local.dropLast())) }
        #expect(throws: Discrepancy.self) { try compareFittedButtons(local, Array(visible.dropFirst())) }
        var swapped = visible
        swapped.swapAt(0, 12)
        #expect(throws: Discrepancy.self) { try compareFittedButtons(local, swapped) }
        var repeated = local
        repeated[15] = local[0]
        #expect(throws: Discrepancy.self) { try compareFittedButtons(repeated, visible) }
    }

    @Test func agreementBetweenTwoWrongGroupsCannotPass() throws {
        let (local, visible) = fixture()
        // Step two in the first radio group has switched from row 0 to row 1.
        let index = 17
        try #require(local[index].control.id == "radio-regular-ltr-1")
        let changes: [(inout FittedResult) -> Void] = [
            { $0.states[0] = 1 },
            { $0.duringAction[0] = 1 },
            { $0.actions[0] += 1 },
            { $0.actions[1] = 0 },
            { $0.recipient = 0 },
            { $0.states.removeLast() },
            { $0.frames[0].origin.y += 1 },
            { $0.frames[0].size.width = 0 },
            { $0.accessibilityFrames[0].origin.x += 1 },
            { $0.accessibilityFrames[1].size.height = 0 },
            { $0.accessibilityFrames.removeAll() },
        ]
        for change in changes {
            var left = local
            var right = visible
            change(&left[index].result)
            change(&right[index].receipt.button)
            #expect(throws: Discrepancy.self) { try validateFittedPresses(left) }
            #expect(throws: Discrepancy.self) { try compareFittedButtons(left, right) }
            #expect(throws: Discrepancy.self) { try compareFittedButtons(local, right) }
        }
    }

    @Test func buttonValuesAndThePointerHaveIndependentWitnesses() throws {
        let (local, visible) = fixture()
        let changes: [(inout VisibleFitted) -> Void] = [
            { $0.control.id = "other" },
            { $0.control.name = "Other" },
            { $0.control.before = .missing },
            { $0.control.after = .string("1") },
            { $0.frame.origin.x += 1 },
            { $0.receipt.downs += 1 },
            { $0.receipt.ups += 1 },
            { $0.receipt.ready = false },
            { $0.receipt.singleClick = false },
            { $0.receipt.up.y += 1 },
            {
                $0.receipt.down = .zero
                $0.receipt.up = .zero
            },
        ]
        for change in changes {
            var bad = visible
            change(&bad[32])
            #expect(throws: Discrepancy.self) { try compareFittedButtons(local, bad) }
        }
        var bad = local
        bad[32].control.before = .string("")
        #expect(throws: Discrepancy.self) { try compareFittedButtons(bad, visible) }
        bad = local
        bad[0].frame.origin.y += 1
        #expect(throws: Discrepancy.self) { try compareFittedButtons(bad, visible) }
        bad = local
        bad[60].control.after = .string("1")
        #expect(throws: Discrepancy.self) { try compareFittedButtons(bad, visible) }
    }
}
