import AppKit
import AppKitTesting

extension HiddenDriver {
    func exerciseSettings(_ fault: Fault, monitor: DesktopMonitor) async throws -> Run {
        let host = try monitor.mount(NotificationSettings(fault: fault), size: NotificationSettings.size)
        defer { host.close() }
        try monitor.check()
        var run = Run(fault: fault)
        let alerts = host.byRole(.button, name: "Alerts", subrole: .switch)
        let level = host.byRole(.slider, name: "Volume")
        let preview = host.byRole(.button, name: "Preview sound")
        let warning = host.byRole(.staticText, name: "Preview unavailable")
        func text(_ identifier: String) throws -> String? {
            try host.byRole(.staticText, identifier: identifier).read().value
        }

        run.record("settings.ready", try text("result"))
        run.record("alerts.count", String(try alerts.all().count))
        run.record("level.count", String(try level.all().count))
        run.record("preview.count", String(try preview.all().count))
        run.record("alerts.initial", try alerts.read().value)
        run.record("level.initial", try level.read().value)
        run.record("changes.initial", try text("changes"))
        try alerts.exactlyOne().press(requiringCenterHit: true)
        run.record("alerts.after", try alerts.read().value)
        run.record("alerts.effect", try text("changes"))
        try monitor.check()

        try level.exactlyOne().requestAdjustment(.increment)
        run.record("level.increased", try level.read().value)
        run.record("level.effect", try text("changes"))
        try level.exactlyOne().requestAdjustment(.decrement)
        run.record("level.restored", try level.read().value)
        run.record("level.lastEffect", try text("changes"))
        run.record("preview.before", try text("result"))
        run.record("validation.initial", try text("validation"))
        run.record("warning.initial", String(try warning.all().count))
        run.record("route.initial", try text("route"))
        try monitor.check()

        try preview.exactlyOne().performAccessibilityPress()
        run.record("preview.outcome", try text("result"))
        do {
            try await warning.requireAbsence(for: .milliseconds(350))
            run.record("warning.observed", "false")
        } catch let failure as AppKitTestError where failure.reason == .unexpectedMatch {
            run.record("warning.observed", "true")
        }
        let validation = host.byRole(.staticText, identifier: "validation")
        let checked = try await validation.wait { $0.value == "Checked" }
        run.record("validation.finished", checked.atLookup.value)
        run.record("warning.finalCount", String(try warning.all().count))
        run.record("preview.final", try text("result"))
        run.previewRoute = try text("route")

        let digest = host.byRole(.checkBox, identifier: "digest")
        func recordDigest(_ phase: String) throws {
            let current = try digest.exactlyOne()
            run.record("digest.\(phase).title", current.atLookup.name)
            run.record("digest.\(phase).value", current.atLookup.value)
            run.record("digest.\(phase).native", try text("digestNative"))
            run.record("digest.\(phase).saved", try text("digestSaved"))
            try monitor.check()
        }
        try recordDigest("initial")
        try digest.exactlyOne().press(requiringCenterHit: true)
        try recordDigest("on")
        try digest.exactlyOne().press(requiringCenterHit: true)
        try recordDigest("off")
        try host.checkIsolation()
        try monitor.check()
        return run
    }
}
