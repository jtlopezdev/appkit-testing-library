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
        let mine = host.byRole(.radioButton, name: "Mine", within: try audience.get())
        let team = host.byRole(.radioButton, name: "Team", within: try audience.get())
        func status(_ id: String) throws -> String? {
            try host.getByRole(.staticText, identifier: id).value
        }

        var run = Run(fault: fault)
        run.record("schedule.ready", try status("receipt"))
        run.record("daily.count", String(try daily.all().count))
        run.record("weekly.count", String(try weekly.all().count))
        run.record("notify.count", String(try notify.all().count))
        run.record("apply.count", String(try apply.all().count))
        run.record("copies.count", String(try copies.all().count))
        run.record("audience.count", String(try audience.all().count))
        let stepper = try copies.get()
        let up = try host.getByRole(.button, subrole: .incrementArrow, within: stepper)
        let down = try host.getByRole(.button, subrole: .decrementArrow, within: stepper)
        run.record("copies.enabled", String(stepper.isEnabled))
        run.record("up.enabled", String(up.isEnabled))
        run.record("down.enabled", String(down.isEnabled))
        run.record("copies.value", try copies.get().value)
        run.record("mine.value", try mine.get().value)
        run.record("team.value", try team.get().value)
        run.record("initial.daily", try daily.get().value)
        run.record("initial.weekly", try weekly.get().value)
        run.record("initial.notify", try notify.get().value)
        run.record("initial.changes", try status("changes"))
        try weekly.get().press(requiringCenterHit: true)
        run.record("weekly.daily", try daily.get().value)
        run.record("weekly.weekly", try weekly.get().value)
        run.record("weekly.change", try status("changes"))
        for step in ["first", "second", "third"] {
            try monitor.check()
            try notify.get().press(requiringCenterHit: true)
            run.record(step + ".notify", try notify.get().value)
            run.record(step + ".change", try status("changes"))
        }
        run.record("before.apply", try status("receipt"))
        try apply.get().press(requiringCenterHit: true)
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
                Check("increment", refusal { try copies.get().adjust(.increment) }),
                Check("copies.afterUp", copies.get().value),
                Check("effect.afterUp", status("effects")),
                Check("decrement", refusal { try copies.get().adjust(.decrement) }),
                Check("copies.afterDown", copies.get().value),
                Check("effect.afterDown", status("effects")),
                Check("chooseTeam", refusal { try team.get().press() }),
                Check("mine", mine.get().value), Check("team", team.get().value),
                Check("effect.afterTeam", status("effects")),
                Check("pointer.afterTeam", status("nativeMouse")),
            ]
        }
        try host.checkIsolation()
        try monitor.check()
        return run
    }
}
