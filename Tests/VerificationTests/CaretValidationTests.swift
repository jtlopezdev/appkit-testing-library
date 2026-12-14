import CoreGraphics
import Foundation
import Testing

struct CaretValidationTests {
    @Test func keepDisagreementsAndUnnecessaryRefusalsSeparate() throws {
        let layout = try #require(CaretLayout.first.first { $0.id == "three" })
        let before = ClickReading(
            id: "three", start: true, keyWindow: true, extraWindows: 0,
            width: 332, height: 28, downs: 0, clicks: 0, keys: 0)
        var click = before
        click.start = false
        click.point = CGPoint(x: 166, y: 14)
        click.downs = 1
        click.clicks = 1
        click.marked = false
        click.selection = NSRange(location: 1, length: 0)
        click.text = "abc"
        var edit = click
        edit.keys = 1
        edit.text = "axbc"
        edit.selection = NSRange(location: 2, length: 0)
        let foreground = VisiblePlacement(
            before: before, clicked: click, edited: edit, initialValue: "abc", clickedValue: "abc",
            editedValue: "axbc")
        let left = CaretEdit(offset: 1, value: "axbc", end: 2)
        let right = CaretEdit(offset: 2, value: "abxc", end: 3)
        func classify(_ raw: CaretEdit, _ decision: CaretDecision) throws -> PlacementOutcome {
            let local = LocalPlacement(id: "three", exact: raw, guarded: decision)
            return try layout.classify(local, foreground)
        }
        #expect(try classify(right, .refused) == .caught)
        #expect(try classify(right, .accepted(right)) == .missed)
        #expect(try classify(left, .refused) == .unnecessary)
        #expect(try classify(left, .accepted(left)) == .matched)
        #expect(throws: Discrepancy.self) { try classify(right, .accepted(left)) }
        #expect(throws: Discrepancy.self) {
            try classify(CaretEdit(offset: 1, value: "abxc", end: 2), .refused)
        }
        let local = LocalPlacement(id: "three", exact: right, guarded: .refused)
        var obstructed = foreground
        var blocked = click
        blocked.extraWindows = 1
        obstructed.waitingForKey = blocked
        #expect(try layout.classify(local, obstructed) == .caught)
        obstructed.waitingForKey?.selection?.location += 1
        #expect(throws: Discrepancy.self) { try layout.classify(local, obstructed) }
        blocked.text = "e\u{301}"
        var clear = blocked
        clear.extraWindows = 0
        #expect(clear.canResume(from: blocked))
        clear.text = "é"
        #expect(!clear.canResume(from: blocked))
        let changes: [(inout VisiblePlacement) -> Void] = [
            { $0.waitingForClick = $0.before }, { $0.waitingForKey = $0.clicked },
            { $0.before.start = false }, { $0.before.downs = 1 }, { $0.before.keyWindow = false },
            { $0.before.extraWindows = 1 }, { $0.before.id = "other" }, { $0.before.width = 333 },
            { $0.clicked.height += 1 }, { $0.clicked.keys = 1 }, { $0.clicked.downs = 2 },
            { $0.clicked.marked = true }, { $0.clicked.selection?.length = 1 },
            { $0.clicked.point?.x += 1 }, { $0.clicked.clicks = 0 }, { $0.clicked.text = "old" },
            { $0.edited.keys = 2 }, { $0.edited.selection = nil }, { $0.edited.selection?.location = 1 },
            { $0.edited.point?.y += 0.5 }, { $0.edited.start = true }, { $0.edited.text = "abc" },
            { $0.initialValue = "" }, { $0.clickedValue = "b" }, { $0.editedValue = "axbb" },
        ]
        for change in changes {
            var altered = foreground
            change(&altered)
            #expect(throws: Discrepancy.self) {
                try layout.classify(local, altered)
            }
        }
    }

    @Test func everyKindOfEditorInEveryGroupNeedsAnAcceptedControl() throws {
        let layouts = CaretLayout.all
        let complete = Array(repeating: PlacementOutcome.matched, count: layouts.count)
        try requirePlacementEvidence(complete)
        var start = 0
        for group in [CaretLayout.first, CaretLayout.second, CaretLayout.third] {
            for kind in [CaretLayout.Control.field, .textKit1, .textKit2] {
                let indices = group.indices.filter { group[$0].control == kind }.map { start + $0 }
                let first = try #require(indices.first)
                var altered = complete
                for index in indices { altered[index] = .unnecessary }
                #expect(throws: Discrepancy.self) { try requirePlacementEvidence(altered) }
                for index in indices { altered[index] = .caught }
                #expect(throws: Discrepancy.self) { try requirePlacementEvidence(altered) }
                altered[first] = .matched
                try requirePlacementEvidence(altered)
                altered[first] = .missed
                #expect(throws: Discrepancy.self) { try requirePlacementEvidence(altered) }
            }
            start += group.count
        }
        #expect(throws: Discrepancy.self) { try requirePlacementEvidence(Array(complete.dropLast())) }
    }

    @Test func includeAllThreeSetsAndBothTextEngines() throws {
        struct Inventory: Decodable {
            struct Study: Decodable {
                let command, visible, quiet: String
                let groups: [Int]
            }
            let caretStudy: Study
            let visibleExamples: [String]
        }
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let bytes = try Data(contentsOf: root.appendingPathComponent("capabilities.json"))
        let inventory = try JSONDecoder().decode(Inventory.self, from: bytes)
        let study = inventory.caretStudy
        #expect(study.command == "make caret-study")
        #expect(!inventory.visibleExamples.contains(study.visible))
        #expect(study.groups == [CaretLayout.first.count, CaretLayout.second.count, CaretLayout.third.count])
        for path in [study.visible, study.quiet] {
            #expect(try !Data(contentsOf: root.appendingPathComponent(path)).isEmpty)
        }
        let layouts = CaretLayout.all
        #expect(CaretLayout.first.count == 25)
        #expect(CaretLayout.second.count == 96)
        #expect(CaretLayout.third.count == 72)
        #expect(Set(layouts.map(\.id)).count == 193)
        #expect(layouts.filter { $0.control == .field }.count == 91)
        #expect(layouts.filter { $0.control == .textKit1 }.count == 51)
        #expect(layouts.filter { $0.control == .textKit2 }.count == 51)
        #expect(throws: Discrepancy.self) { try classifyPlacements([], []) }
    }
}
