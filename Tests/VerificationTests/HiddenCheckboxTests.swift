import AppKit
import AppKitTesting
import Testing

extension ReferenceStudies.HiddenCheckboxTests {
    @Test func checkOrdinaryAndCenterPressesInSeparatePanes() async throws {
        let monitor = DesktopMonitor()
        defer { monitor.stop() }
        var observations: [LocalCheckbox] = []
        for group in CheckboxGroup.all {
            await Task.yield()
            try monitor.check()
            let ordinary = try press(group, strict: false)
            let checked = try press(group, strict: true)
            for row in group.widths.indices {
                let observation = LocalCheckbox(
                    ordinary: ordinary[row].reading, strict: checked[row].reading,
                    centerHit: checked[row].hit, accepted: checked[row].accepted)
                try #require(observation.ordinary.overlay == group.overlay(row))
                try #require(observation.strict.overlay == group.overlay(row))
                try group.validate(observation, row: row)
                observations.append(observation)
            }
            try monitor.check()
        }
        if let path = ProcessInfo.processInfo.environment["APPKIT_TESTING_CHECKBOX_EXPORT"] {
            try JSONEncoder().encode(observations).write(to: URL(fileURLWithPath: path), options: .atomic)
        }
    }

    private struct Result {
        let hit: Bool
        let accepted: Bool
        let reading: CheckboxReading
    }

    private func press(_ group: CheckboxGroup, strict: Bool) throws -> [Result] {
        let panel = CheckboxPane(group)
        let host = try AppKitHost(panel, size: panel.bounds.size)
        defer { host.close() }
        var observations = [Result]()
        for row in group.widths.indices {
            let target = host.byRole(.checkBox, name: group.title, identifier: group.identifier(row))
            let box = try target.exactlyOne()
            try #require(box.atLookup.isEnabled && box.atLookup.checkState == .off)
            try #require(panel.buttons[row].state == .off && panel.reading(row).actions == 0)
            let hit = try box.geometry.centerHit == .target
            var accepted = true
            do {
                try box.press(requiringCenterHit: strict)
            } catch let error as AppKitTestError where strict && error.reason == .notHittable {
                accepted = false
            }
            let after = panel.reading(row)
            try #require(try target.read().value == String(after.state))
            try host.checkIsolation()
            observations.append(Result(hit: hit, accepted: accepted, reading: after))
        }
        for row in group.widths.indices {
            try #require(panel.reading(row) == observations[row].reading)
        }
        return observations
    }
}
