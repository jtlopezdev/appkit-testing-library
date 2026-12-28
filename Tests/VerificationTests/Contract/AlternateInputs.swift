// SPDX-FileCopyrightText: 2026 AppKitTesting contributors
// SPDX-License-Identifier: MPL-2.0

/// Fresh fixtures changing one input or observation each. Never replace the original
/// negative controls in the main export or the saved comparison.
struct AlternateInputs: Codable {
    let order: Run
    let shortcuts: Run
    let revision: Run
    let label: Run
    let save: SaveRepaint

    func validate() throws {
        try validateCenterOrder(order)
        try save.validate()
        var address = expectedLabel(.labelHealthy)
        address.mouseDowns = "0"
        address.windowMouseDowns = "0"
        address.labelRoute = [
            Check("delivery", "selected"), Check("sender.overrides", "0"),
            Check("sender.position", "0+5"), Check("sender.insert", "q"),
            Check("sender.intercepts", "1"), Check("sender.selection", "1+0"),
            Check("sender.result", "qn"),
        ]
        guard label == address else {
            throw Discrepancy("Expected one Select All interception and no mouse override.")
        }

        var buttons = expectedShortcuts(.shortcutsHealthy)
        buttons.mouseDowns = "0"
        buttons.shortcutRoute = expectedShortcutRoute(.shortcutsHealthy, .hidden)
        buttons.linkRoute = "0 link, 1 intercepted"
        guard shortcuts == buttons else {
            throw Discrepancy("Window Command-K changed the shortcut workflow or missed interception.")
        }

        var editor = expectedRevision(.revisionHealthy)
        editor.mouseDowns = "0"
        guard let original = expectedRevisionRoute(.revisionHealthy, .hidden) else {
            throw Discrepancy("Missing direct editor contract.")
        }
        editor.revisionRoute =
            Array(original.prefix(3)) + [
                Check("heading.start", "3+0"), Check("heading.moved", "3+0"),
                Check("heading.intercepts", "1"), Check("heading.edit", "Log!"),
            ]
        guard revision == editor else {
            throw Discrepancy("Window Command-Left changed the revision workflow or missed interception.")
        }
    }

    func verify(against proof: Proof) throws {
        try validate()
        try proof.verifyCenterOrder(order)
        let visible = try proof.visibleRuns()
        guard let history = visible.first(where: { $0.fault == .historyHealthy }) else {
            throw Discrepancy("Missing visible save.")
        }
        try save.verify(against: history)
        guard let address = visible.first(where: { $0.fault == .labelHealthy }),
            address.checks == label.checks, let sender = address.labelRoute, sender.count == 7,
            sender[1] == Check("sender.overrides", "1"), let measured = label.labelRoute,
            sender.suffix(5).elementsEqual(measured.suffix(5))
        else { throw Discrepancy("The sender selection, interception or next edit differs.") }
        guard let buttons = visible.first(where: { $0.fault == .shortcutsHealthy }),
            buttons.checks == shortcuts.checks, buttons.linkRoute == shortcuts.linkRoute,
            let editor = visible.first(where: { $0.fault == .revisionHealthy }),
            editor.checks == revision.checks, let route = editor.revisionRoute,
            let observed = revision.revisionRoute, route.count == 10,
            route[3..<7].elementsEqual(observed.suffix(4))
        else {
            throw Discrepancy("The fresh window shortcut probes disagree with the visible routes.")
        }
    }
}

/// A prediction for two fixed, opaque indicators. Keep the raw forced
/// redraws and pending bits separate from the visible pixel readings.
struct SaveRepaint: Codable {
    let history: Run
    let pending: [Bool]

    func validate() throws {
        var expected = expectedHistory(.historyHealthy)
        expected.mouseDowns = "0"
        expected.historyRoute = expectedHistoryRoute(.historyHealthy, .hidden)
        guard history == expected, pending == [true, false] else {
            throw Discrepancy("Expected only Current to request display and both indicators to redraw blue.")
        }
    }

    func verify(against visible: Run) throws {
        try validate()
        guard visible.fault == .historyHealthy, visible.checks == history.checks,
            let before = history.historyRoute?.first(where: { $0.key == "before.repaint" }),
            let after = history.historyRoute?.first(where: { $0.key == "saved.repaint" }),
            let initial = before.value?.split(separator: " "),
            let forced = after.value?.split(separator: " "),
            initial.count == pending.count, forced.count == pending.count
        else { throw Discrepancy("Missing or different save workflow.") }
        let predicted = pending.indices.map { pending[$0] ? forced[$0] : initial[$0] }.joined(separator: " ")
        let frames = visible.historyRoute?.filter { $0.key == before.key || $0.key == after.key }
        guard frames == [before, Check(after.key, predicted)] else {
            throw Discrepancy("The pending layers failed to predict the two visible save indicators.")
        }
    }
}
