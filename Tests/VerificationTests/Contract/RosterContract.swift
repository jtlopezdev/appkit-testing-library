// Compare the last location of each contiguous run of drag events with
// identical metadata. AppKit coalesces motion. Visits are checked separately.
func expectedRoster(_ fault: Fault) -> Run {
    var run = Run(fault: fault)
    for key in ["ari", "bo", "tue", "wed", "thu", "publish"] {
        run.record(key + ".count", "1")
    }
    run.record("roster.before", "No roster")

    func observe(
        _ step: String, _ state: String, _ status: String, _ visits: String, _ input: String, _ n: Int
    ) {
        run.record(step + ".roster", state)
        run.record(step + ".status", status)
        run.record(step + ".visits", visits)
        run.record(step + ".input", input)
        run.record(step + ".counts", "\(n) down, \(n) up, 0 AX, 0 slots")
    }

    observe("initial", "Tue Jo | Wed Kim | Thu Lee", "Choose a shift", "None", "Idle", 0)

    let wed = fault == .replacedShift ? "Ari" : "Kim Ari"
    observe(
        "add", "Tue Jo | Wed \(wed) | Thu Lee",
        fault == .replacedShift ? "Set Wed to Ari" : "Added Ari to Wed",
        fault == .missedShiftPreview ? "Wed" : "Tue Wed",
        "Ari D1/0/8/1.0@64.0,32.0 M1/0/8/1.0@512.0,32.0 U1/0/8/0.0@512.0,32.0", 1)

    let thu = fault == .acceptedLockedShift ? "Bo" : "Lee"
    let previous = "Tue Jo | Wed \(wed) | Thu \(thu)"
    observe(
        "locked", previous, fault == .acceptedLockedShift ? "Set Thu to Bo" : "Thu locked", "Thu",
        "Bo D1/0/0/1.0@64.0,32.0 M1/0/0/1.0@288.0,32.0 U1/0/0/0.0@288.0,32.0", 2)

    let tue = fault == .wrongShiftMember ? "Ari" : "Bo"
    let final = "Tue \(tue) | Wed \(wed) | Thu \(thu)"
    let shown = fault == .staleShiftDisplay ? previous : final
    observe(
        "assign", shown, "Set Tue to \(tue)", "Tue",
        "Bo D1/0/0/1.0@64.0,32.0 M1/0/0/1.0@288.0,-96.0 U1/0/0/0.0@288.0,-96.0", 3)

    let saved = fault == .savedOldRoster ? previous : final
    run.record("roster.receipt", "Published \(fault == .duplicateRoster ? 2 : 1) \(saved)")
    run.record("roster.after", shown)
    return run
}
