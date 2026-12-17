import AppKit
import AppKitTesting
import Testing

extension ReferenceStudies.HiddenFittedTests {
    @Test func wholeGroupDuringAndAfterEveryPress() async throws {
        let monitor = DesktopMonitor()
        defer { monitor.stop() }
        var observations = [LocalFitted]()
        for group in FittedGroup.all {
            await Task.yield()
            try monitor.check()
            let pane = FittedPane(group)
            let host = try AppKitHost(pane, size: pane.bounds.size)
            defer { host.close() }
            let role: NSAccessibility.Role =
                switch group.kind {
                case .checkbox: .checkBox
                case .radio: .radioButton
                case .push, .toggle: .button
                }
            let initial = pane.result
            try #require(initial.states == Array(repeating: 0, count: FittedGroup.titles.count))
            for row in FittedGroup.steps {
                let query = host.byRole(
                    role, name: FittedGroup.titles[row], identifier: group.identifier(row))
                let target = try query.exactlyOne()
                let geometry = try target.geometry
                try #require(geometry.centerHit == .target && target.atLookup.isEnabled)
                let id = try #require(target.atLookup.identifier)
                let name = try #require(target.atLookup.name)
                let before = FittedValue(target.atLookup.value)
                try target.press(requiringCenterHit: true)
                let after = FittedValue(try query.read().value)
                let result = pane.result
                try #require(result.frames == initial.frames)
                try #require(result.accessibilityFrames == initial.accessibilityFrames)
                let reading = FittedControl(id: id, name: name, before: before, after: after)
                observations.append(LocalFitted(control: reading, frame: geometry.frame, result: result))
                try host.checkIsolation()
            }
            try monitor.check()
        }
        try validateFittedPresses(observations)
        if let path = ProcessInfo.processInfo.environment["APPKIT_TESTING_FITTED_EXPORT"] {
            try JSONEncoder().encode(observations).write(to: URL(fileURLWithPath: path), options: .atomic)
        }
    }
}
