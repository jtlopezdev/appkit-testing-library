import CoreGraphics
import Foundation
import Testing

struct CheckboxValidationTests {
    @Test func checkboxStudyHasItsOwnVisibleCommand() throws {
        struct Inventory: Decodable {
            struct Study: Decodable {
                let command, visible, quiet: String
                let groups, layouts: Int
            }
            struct Command: Decodable {
                let command: String
                let usesDesktop: Bool
            }
            let checkboxStudy: Study
            let visibleExamples: [String]
            let commands: [Command]
        }
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let bytes = try Data(contentsOf: root.appendingPathComponent("capabilities.json"))
        let inventory = try JSONDecoder().decode(Inventory.self, from: bytes)
        let study = inventory.checkboxStudy
        #expect(study.command == "make checkbox-study")
        #expect(study.groups == CheckboxGroup.all.count)
        #expect(study.layouts == CheckboxGroup.all.flatMap(\.widths).count)
        #expect(inventory.commands.filter { $0.command == study.command }.map(\.usesDesktop) == [true])
        #expect(!inventory.visibleExamples.contains(study.visible))
        for path in [study.visible, study.quiet] {
            #expect(try !Data(contentsOf: root.appendingPathComponent(path)).isEmpty)
        }
    }

    @Test func thereAreThreeSetsOf168Layouts() throws {
        let groups = CheckboxGroup.all
        #expect(groups.count == 36)
        #expect(groups.filter(\.paired).count == 12)
        #expect(Set(groups.map(\.id)).count == groups.count)
        let identifiers = groups.flatMap { group in group.widths.indices.map(group.identifier) }
        #expect(Set(identifiers).count == 504)
        for group in groups {
            #expect(group.widths.count == 14)
            if group.paired {
                #expect(group.widths.prefix(7).elementsEqual(group.widths.suffix(7)))
                #expect(Set(group.widths).count == 7)
                for row in 0..<7 {
                    #expect(group.overlay(row) == nil)
                    let cover = try #require(group.overlay(row + 7))
                    let box = group.frame(row + 7)
                    #expect(!cover.contains(CGPoint(x: box.midX, y: box.midY)))
                    #expect(cover.contains(CGPoint(x: box.midX.rounded(), y: box.midY)))
                }
            } else {
                #expect(group.widths == group.widths.sorted())
                #expect(Set(group.widths).count == group.widths.count)
            }
        }
        let (local, visible) = controls()
        let counts = try compareCheckboxes(local, visible)
        #expect(counts.matches == 456 && counts.prevented == 48)
        #expect(counts.misses == 0 && counts.extraRefusals == 0)
        try counts.requireEvidence()
        #expect(throws: Discrepancy.self) { try compareCheckboxes([], []) }
        #expect(throws: Discrepancy.self) { try compareCheckboxes(local, visible + [visible[0]]) }
        #expect(throws: Discrepancy.self) { try compareCheckboxes(Array(local.dropLast()), visible) }
        #expect(throws: Discrepancy.self) { try compareCheckboxes(local.reversed(), visible) }
        #expect(throws: Discrepancy.self) { try compareCheckboxes(local, visible.reversed()) }
    }

    @Test func refusalsAndWrongPredictionsAreDifferentOutcomes() throws {
        var (local, visible) = controls()
        local[4].centerHit = false
        local[4].accepted = false
        local[4].strict.actions = 0
        local[4].strict.state = 0
        let measured = try compareCheckboxes(local, visible)
        try measured.requireEvidence()
        #expect(measured.matches == 455 && measured.extraRefusals == 1)
        visible[8].receipt.button.actions = 0
        visible[8].receipt.button.state = 0
        visible[8].after = "0"
        let missed = try compareCheckboxes(local, visible)
        #expect(missed.matches == 454 && missed.misses == 1)
        let expectedID = visible[8].id
        do {
            try missed.requireEvidence()
            Issue.record("An accepted press must match its click.")
        } catch let error as Discrepancy {
            #expect(error.description.contains(expectedID))
        }
    }

    @Test func eachGroupNeedsBothControlOutcomes() throws {
        let (local, visible) = controls()
        for group in CheckboxGroup.all.indices {
            let start = group * 14
            var refused = local
            for index in start..<(start + 14) {
                refused[index].accepted = false
                refused[index].centerHit = false
                refused[index].strict.state = 0
                refused[index].strict.actions = 0
            }
            #expect(throws: Discrepancy.self) { try compareCheckboxes(refused, visible).requireEvidence() }
            var alwaysOn = visible
            alwaysOn[start + 13].receipt.button.actions = 1
            alwaysOn[start + 13].receipt.button.state = 1
            alwaysOn[start + 13].after = "1"
            #expect(throws: Discrepancy.self) { try compareCheckboxes(local, alwaysOn).requireEvidence() }
        }
    }

    @Test func overlayLocationRoutingAndActionsAreIndependentChecks() throws {
        let (local, visible) = controls()
        for group in CheckboxGroup.all.indices where CheckboxGroup.all[group].paired {
            let first = group * 14
            let covered = first + 7
            let row = visible[covered].receipt
            try #require(row.button.overlay != nil)
            let changes: [(inout CheckboxReading) -> Void] = [
                { $0.overlay = nil }, { $0.overlay?.origin.x += 1 },
                { $0.overlayDowns = 1 }, { $0.overlayUps = 1 },
            ]
            for change in changes {
                var foreground = visible
                change(&foreground[covered].receipt.button)
                #expect(throws: Discrepancy.self) { try compareCheckboxes(local, foreground) }
                var quiet = local
                change(&quiet[covered].ordinary)
                #expect(throws: Discrepancy.self) { try compareCheckboxes(quiet, visible) }
                quiet = local
                change(&quiet[covered].strict)
                #expect(throws: Discrepancy.self) { try compareCheckboxes(quiet, visible) }
            }
            for index in [first, covered] {
                var foreground = visible
                let frame = foreground[index].receipt.button.frame
                let center = CGPoint(x: frame.midX, y: frame.midY)
                foreground[index].receipt.down = center
                foreground[index].receipt.up = center
                #expect(throws: Discrepancy.self) { try compareCheckboxes(local, foreground) }
            }
            var quiet = local
            quiet[covered].accepted = false
            quiet[covered].centerHit = false
            quiet[covered].strict.actions = 0
            quiet[covered].strict.state = 0
            #expect(throws: Discrepancy.self) { try compareCheckboxes(quiet, visible).requireEvidence() }
        }
    }

    @Test func aRealClickNeedsMatchingGeometryInputAndOutcome() throws {
        let (local, visible) = controls()
        let errors: [(inout VisibleCheckbox) -> Void] = [
            { $0.id = "other" }, { $0.title = "Changed" }, { $0.before = nil }, { $0.after = "0" },
            { $0.frame.size.height += 1 }, { $0.receipt.button.id = "other" },
            { $0.receipt.button.state = 0 },
            { $0.receipt.button.actions = 2 }, { $0.receipt.button.frame.origin.y -= 1 },
            { $0.receipt.button.accessibilityFrame.size.width -= 1 }, { $0.receipt.down.x += 1 },
            { $0.receipt.up.x -= 1 }, { $0.receipt.downs += 1 }, { $0.receipt.ups -= 1 },
            { $0.receipt.singleClick = false }, { $0.receipt.ready = false },
        ]
        for change in errors {
            var sample = visible
            change(&sample[8])
            #expect(throws: Discrepancy.self) { try compareCheckboxes(local, sample) }
        }
        let changes: [(inout LocalCheckbox) -> Void] = [
            { $0.ordinary.id = "other" }, { $0.ordinary.state = 0 }, { $0.ordinary.actions = 0 },
            { $0.strict.id = "other" }, { $0.strict.actions = 2 }, { $0.strict.frame.size.height += 1 },
            { $0.strict.accessibilityFrame.size.width += 1 }, { $0.centerHit = false },
            { $0.accepted = false },
        ]
        for change in changes {
            var sample = local
            change(&sample[8])
            #expect(throws: Discrepancy.self) { try compareCheckboxes(sample, visible) }
        }
    }

    @Test func aFrameShiftCannotHideBehindAnUnchangedSize() throws {
        let (local, foreground) = controls()
        var changed = foreground
        changed[0].frame.origin.x += 1
        #expect(throws: Discrepancy.self) { try compareCheckboxes(local, changed) }
        changed[0].receipt.button.accessibilityFrame.origin.x += 1
        #expect(throws: Discrepancy.self) { try compareCheckboxes(local, changed) }
        changed[0].frame.origin.x -= 1
        #expect(throws: Discrepancy.self) { try compareCheckboxes(local, changed) }
        var quiet = local
        quiet[0].strict.accessibilityFrame.origin.y -= 0.5
        #expect(throws: Discrepancy.self) { try compareCheckboxes(quiet, foreground) }
        quiet[0].ordinary.accessibilityFrame.origin.y -= 0.5
        #expect(throws: Discrepancy.self) { try compareCheckboxes(quiet, foreground) }
        quiet[0].strict.accessibilityFrame.origin.y += 0.5
        #expect(throws: Discrepancy.self) { try compareCheckboxes(quiet, foreground) }
    }

    private func controls() -> ([LocalCheckbox], [VisibleCheckbox]) {
        var hidden = [LocalCheckbox]()
        var visible = [VisibleCheckbox]()
        for group in CheckboxGroup.all {
            for row in group.widths.indices {
                let frame = group.frame(row)
                var point = CGPoint(x: frame.midX, y: frame.midY)
                if group.paired {
                    let delta = frame.midX.rounded() - frame.midX
                    point.x += row < 7 ? delta : -3 * delta
                }
                let on = row != 13 && !(group.paired && row == 6)
                let ordinary = CheckboxReading(
                    id: group.identifier(row), frame: frame, accessibilityFrame: frame,
                    state: 1, actions: 1, overlay: group.overlay(row))
                var checked = ordinary
                if !on {
                    checked.state = 0
                    checked.actions = 0
                }
                hidden.append(LocalCheckbox(ordinary: ordinary, strict: checked, centerHit: on, accepted: on))
                let input = CheckboxReceipt(
                    button: checked, down: point, up: point, downs: row + 1, ups: row + 1,
                    singleClick: true, ready: true)
                visible.append(
                    VisibleCheckbox(
                        id: ordinary.id, title: group.title, frame: frame, before: "0",
                        after: on ? "1" : "0", receipt: input))
            }
        }
        return (hidden, visible)
    }
}
