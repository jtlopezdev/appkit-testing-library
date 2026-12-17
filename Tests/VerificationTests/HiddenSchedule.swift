import AppKit
import AppKitTesting

extension HiddenDriver {
    func exerciseSchedule(_ fault: Fault, monitor: DesktopMonitor) throws -> Run {
        let host = try monitor.mount(SchedulePane(fault: fault), size: SchedulePane.size)
        defer { host.close() }
        try monitor.check()
        let daily = host.byRole(.radioButton, name: "Daily")
        let weekly = host.byRole(.radioButton, name: "Weekly")
        let notify = host.byRole(.checkBox, name: "Notifications")
        let apply = host.byRole(.button, name: "Apply")
        let copies = host.byRole(.incrementor, name: "Copies")
        let audience = host.byRole(.radioGroup, name: "Audience")
        let mine = host.byRole(.radioButton, name: "Mine", within: try audience.exactlyOne())
        let team = host.byRole(.radioButton, name: "Team", within: try audience.exactlyOne())
        func status(_ id: String) throws -> String? {
            try host.byRole(.staticText, identifier: id).read().value
        }

        var run = Run(fault: fault)
        run.record("schedule.ready", try status("receipt"))
        run.record("daily.count", String(try daily.all().count))
        run.record("weekly.count", String(try weekly.all().count))
        run.record("notify.count", String(try notify.all().count))
        run.record("apply.count", String(try apply.all().count))
        run.record("copies.count", String(try copies.all().count))
        run.record("audience.count", String(try audience.all().count))
        let stepper = try copies.exactlyOne()
        let up = try host.byRole(.button, subrole: .incrementArrow, within: stepper).exactlyOne()
        let down = try host.byRole(.button, subrole: .decrementArrow, within: stepper).exactlyOne()
        run.record("copies.enabled", String(stepper.atLookup.isEnabled))
        run.record("up.enabled", String(up.atLookup.isEnabled))
        run.record("down.enabled", String(down.atLookup.isEnabled))
        run.record("copies.value", try copies.read().value)
        run.record("mine.value", try mine.read().value)
        run.record("team.value", try team.read().value)
        run.record("initial.daily", try daily.read().value)
        run.record("initial.weekly", try weekly.read().value)
        run.record("initial.notify", try notify.read().value)
        run.record("initial.changes", try status("changes"))
        try weekly.exactlyOne().press(requiringCenterHit: true)
        run.record("weekly.daily", try daily.read().value)
        run.record("weekly.weekly", try weekly.read().value)
        run.record("weekly.change", try status("changes"))
        for step in ["first", "second", "third"] {
            try monitor.check()
            try notify.exactlyOne().press(requiringCenterHit: true)
            run.record(step + ".notify", try notify.read().value)
            run.record(step + ".change", try status("changes"))
        }
        run.record("before.apply", try status("receipt"))
        try apply.exactlyOne().press(requiringCenterHit: true)
        run.record("schedule.receipt", try status("receipt"))
        run.mouseDowns = try status("pointer")

        if fault == .scheduleHealthy {
            func refusal(_ action: () throws -> Void) throws -> String? {
                do {
                    try action()
                    return nil
                } catch let error as AppKitTestError where error.reason == .unsupported {
                    return error.reason.rawValue
                }
            }
            run.nativeControls = try [
                Check("increment", refusal { try copies.exactlyOne().requestAdjustment(.increment) }),
                Check("copies.afterUp", copies.read().value),
                Check("effect.afterUp", status("effects")),
                Check("decrement", refusal { try copies.exactlyOne().requestAdjustment(.decrement) }),
                Check("copies.afterDown", copies.read().value),
                Check("effect.afterDown", status("effects")),
                Check("chooseTeam", refusal { try team.exactlyOne().press() }),
                Check("mine", mine.read().value), Check("team", team.read().value),
                Check("effect.afterTeam", status("effects")),
                Check("pointer.afterTeam", status("nativeMouse")),
            ]
        }
        try host.checkIsolation()
        try monitor.check()
        return run
    }
}
