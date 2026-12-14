import CoreGraphics
import Foundation

enum PlacementOutcome: String, CaseIterable {
    case matched, missed, caught, unnecessary
}

extension CaretLayout {
    /// Check each edit against the original string independently. Equal text
    /// alone would miss an insertion on the other side of a repeated letter.
    func validate(_ edit: CaretEdit) throws {
        var units = Array(initial.utf16)
        let offset = edit.offset
        guard offset >= 0, offset <= units.count, edit.end == offset + 1,
            initial.utf16.index(initial.utf16.startIndex, offsetBy: offset).samePosition(in: initial) != nil
        else { throw Discrepancy("Invalid insertion index for \(id).") }
        units.insert(120, at: offset)  // One lowercase x.
        guard units.elementsEqual(edit.value.utf16) else {
            throw Discrepancy("The next key missed the reported caret in \(id).")
        }
    }

    func check(_ local: LocalPlacement) throws {
        guard local.id == id else { throw Discrepancy("Missing or reordered hidden layout \(id).") }
        try validate(local.exact)
        if case .accepted(let guarded) = local.guarded {
            try validate(guarded)
            guard guarded.offset == local.exact.offset else {
                throw Discrepancy("The stable-index check changed the local insertion index in \(id).")
            }
        }
    }

    func classify(_ local: LocalPlacement, _ visible: VisiblePlacement) throws -> PlacementOutcome {
        try check(local)
        let before = visible.before
        let click = visible.clicked
        let edit = visible.edited
        if let blocked = visible.waitingForClick, !before.canResume(from: blocked) {
            throw Discrepancy("State changed while waiting to click \(id).")
        }
        if let blocked = visible.waitingForKey, !click.canResume(from: blocked) {
            throw Discrepancy("State changed while waiting to type in \(id).")
        }
        for sample in [before, click, edit] {
            guard sample.id == id, sample.keyWindow, sample.extraWindows == 0,
                sample.width == frame.width, sample.height == frame.height
            else { throw Discrepancy("Unexpected window or control for \(id).") }
        }
        guard before.start, before.downs == 0, before.keys == 0, before.clicks == 0,
            before.point == nil, before.text == nil, before.selection == nil, before.marked == nil,
            visible.initialValue.utf16.elementsEqual(initial.utf16)
        else { throw Discrepancy("Unexpected starting state for \(id).") }
        guard !click.start, !edit.start, click.downs == 1, edit.downs == 1,
            click.clicks == 1, edit.clicks == 1, click.keys == 0, edit.keys == 1,
            let point = click.point, edit.point == point,
            abs(point.x - frame.width / 2) <= 0.5, abs(point.y - frame.height / 2) <= 0.5
        else { throw Discrepancy("Expected one center click and one key in \(id).") }
        guard click.marked == false, edit.marked == false,
            let first = click.selection, first.length == 0, let last = edit.selection, last.length == 0,
            let clicked = click.text, let edited = edit.text,
            clicked.utf16.elementsEqual(initial.utf16),
            clicked.utf16.elementsEqual(visible.clickedValue.utf16),
            edited.utf16.elementsEqual(visible.editedValue.utf16)
        else { throw Discrepancy("Missing or inconsistent focused editor in \(id).") }
        try validate(CaretEdit(offset: first.location, value: edited, end: last.location))
        let agrees = local.exact.offset == first.location
        switch local.guarded {
        case .accepted: return agrees ? .matched : .missed
        case .refused: return agrees ? .unnecessary : .caught
        }
    }
}

func classifyPlacements(_ hidden: [LocalPlacement], _ foreground: [VisiblePlacement]) throws
    -> [PlacementOutcome]
{
    let layouts = CaretLayout.all
    guard hidden.count == layouts.count, foreground.count == layouts.count else {
        throw Discrepancy("Expected exactly \(layouts.count) placements in each driver.")
    }
    return try layouts.indices.map { try layouts[$0].classify(hidden[$0], foreground[$0]) }
}

func requirePlacementEvidence(_ outcomes: [PlacementOutcome]) throws {
    guard outcomes.contains(.matched), !outcomes.contains(.missed) else {
        throw Discrepancy("No accepted placements or an accepted placement differed from a real click.")
    }
    let groups = [CaretLayout.first, CaretLayout.second, CaretLayout.third]
    guard outcomes.count == CaretLayout.all.count else {
        throw Discrepancy("The placement study is incomplete.")
    }
    var start = 0
    for group in groups {
        let results = outcomes[start..<(start + group.count)]
        for kind in [CaretLayout.Control.field, .textKit1, .textKit2] {
            guard zip(group, results).contains(where: { $0.control == kind && $1 == .matched }) else {
                throw Discrepancy("No accepted placements for \(kind) in the \(group.count)-layout set.")
            }
        }
        start += group.count
    }
}
