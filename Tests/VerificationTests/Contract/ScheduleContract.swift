/// The radio pair, mixed checkbox and Apply share a specification. Stepper
/// and segment values are paired only before trying the distinct action paths.
func expectedSchedule(_ fault: Fault) -> Run {
    var run = Run(fault: fault)
    run.record("schedule.ready", "Unsaved")
    run.record("daily.count", "1")
    run.record("weekly.count", "1")
    run.record("notify.count", "1")
    run.record("apply.count", "1")
    run.record("copies.count", "1")
    run.record("audience.count", "1")
    run.record("copies.enabled", "true")
    run.record("up.enabled", "false")
    run.record("down.enabled", "false")
    run.record("copies.value", "5")
    run.record("mine.value", "1")
    run.record("team.value", "0")
    run.record("initial.daily", "1")
    run.record("initial.weekly", "0")
    run.record("initial.notify", fault == .lostMixed ? "0" : "2")
    run.record("initial.changes", "Unchanged")
    run.record("weekly.daily", fault == .weeklyReverted ? "1" : "0")
    run.record("weekly.weekly", fault == .weeklyReverted ? "0" : "1")
    let feedback =
        switch fault {
        case .weeklyReverted: "Daily, change 1"
        case .staleCadence: "Unchanged"
        default: "Weekly, change 1"
        }
    run.record("weekly.change", feedback)
    run.record("first.notify", "1")
    run.record("first.change", "On, change 2")
    run.record("second.notify", "0")
    run.record("second.change", "Off, change 3")
    run.record("third.notify", fault == .lostMixed ? "1" : "2")
    run.record("third.change", fault == .lostMixed ? "On, change 4" : "Mixed, change 4")
    run.record("before.apply", "Unsaved")
    let receipt =
        switch fault {
        case .weeklyReverted, .wrongCadence: "Applied 1 Daily Mixed"
        case .lostMixed: "Applied 1 Weekly On"
        case .doubleApply: "Applied 2 Weekly Mixed"
        default: "Applied 1 Weekly Mixed"
        }
    run.record("schedule.receipt", receipt)
    return run
}

/// The parent and its arrow regions are separate XCUIElements. Two independent
/// samples and a full export on this exact configuration reported a hittable
/// parent. Keep the original expectation everywhere else, including simulations.
struct StepperContract: Sendable {
    static let original = StepperContract()
    let parentHittable: String

    private init() { parentHittable = "false" }

    init(operatingSystem: String, architecture: String, xcode: String, swift: String) {
        let measured =
            operatingSystem == "macOS 15.8.3 (24H241)" && architecture == "arm64"
            && xcode == "Xcode 26.3\nBuild version 17C529"
            && swift == "Apple Swift version 6.2.4 (swiftlang-6.2.4.1.4 clang-1700.6.4.2)"
        parentHittable = measured ? "true" : "false"
    }
}

func expectedNativeControls(_ lane: Lane, stepper: StepperContract = .original) -> [Check] {
    switch lane {
    case .hidden:
        [
            Check("increment", "unsupported"), Check("copies.afterUp", "5"),
            Check("effect.afterUp", "Unchanged"),
            Check("decrement", "unsupported"), Check("copies.afterDown", "5"),
            Check("effect.afterDown", "Unchanged"),
            Check("chooseTeam", "unsupported"), Check("mine", "1"), Check("team", "0"),
            Check("effect.afterTeam", "Unchanged"),
            Check("pointer.afterTeam", "0 up, 0 down, 0 segment"),
        ]
    case .visible:
        [
            Check("stepper.hittable", stepper.parentHittable),
            Check("up.hittable", "true"), Check("down.hittable", "true"),
            Check("copies.afterUp", "6"), Check("effect.afterUp", "Copies 6, event 1"),
            Check("pointer.afterUp", "1 up, 0 down, 0 segment"),
            Check("copies.afterDown", "5"), Check("effect.afterDown", "Copies 5, event 2"),
            Check("pointer.afterDown", "1 up, 1 down, 0 segment"),
            Check("mine", "0"), Check("team", "1"), Check("effect.afterTeam", "Team, event 3"),
            Check("pointer.afterTeam", "1 up, 1 down, 1 segment"),
        ]
    }
}
