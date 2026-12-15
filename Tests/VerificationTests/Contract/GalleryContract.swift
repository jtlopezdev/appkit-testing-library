// Expected event signatures are independent of the custom views. Each entry
// retains the phase, click count, button number, flags, pressure and location.
func expectedGallery(_ fault: Fault) -> Run {
    var run = Run(fault: fault)
    run.record("a.count", "1")
    run.record("b.count", "1")
    run.record("c.count", "1")
    run.record("d.count", "1")
    func observe(
        _ step: String, selection: String, preview: String = "No preview", opened: String = "Closed",
        comparison: String = "No comparison", events: String, pairs: Int
    ) {
        run.record(step + ".selection", selection)
        run.record(step + ".preview", preview)
        run.record(step + ".open", opened)
        run.record(step + ".comparison", comparison)
        run.record(step + ".events", events)
        run.record(step + ".counts", "\(pairs) down, \(pairs) up, 0 AX")
    }
    observe("initial", selection: "None", events: "Idle", pairs: 0)
    observe(
        "single", selection: "A", events: "A D1/0/0/1.0/60.0/28.0 U1/0/0/0.0/60.0/28.0", pairs: 1)
    observe(
        "range", selection: fault == .missingRange ? "C" : "A B C",
        events: "C D1/0/2/1.0/60.0/28.0 U1/0/2/0.0/60.0/28.0", pairs: 2)
    let toggled: String =
        switch fault {
        case .ignoredCommandToggle: "A B C"
        case .missingRange: "B C"
        default: "A C"
        }
    observe(
        "toggle", selection: toggled, events: "B D1/0/16/1.0/60.0/28.0 U1/0/16/0.0/60.0/28.0", pairs: 3)
    observe(
        "option", selection: fault == .optionChangesSelection ? "D" : toggled, preview: "Preview D",
        events: "D D1/0/8/1.0/60.0/28.0 U1/0/8/0.0/60.0/28.0", pairs: 4)
    let opened: String =
        switch fault {
        case .ignoredFrameOpen: "Closed"
        case .wrongFrame: "Opened 1 A"
        case .duplicateFrameOpen: "Opened 2 C"
        default: "Opened 1 C"
        }
    observe(
        "double", selection: "C", preview: "Preview D", opened: opened,
        events: "C D1/0/0/1.0/60.0/28.0 U1/0/0/0.0/60.0/28.0 D2/0/0/1.0/60.0/28.0 U2/0/0/0.0/60.0/28.0",
        pairs: 6)
    observe(
        "compare", selection: "C", preview: "Preview B", opened: opened,
        comparison: fault == .ignoredAlternateOpen ? "No comparison" : "Compare B with C",
        events: "B D1/0/10/1.0/60.0/28.0 U1/0/10/0.0/60.0/28.0 D2/0/10/1.0/60.0/28.0 U2/0/10/0.0/60.0/28.0",
        pairs: 8)
    run.record("windows.mouse", "16 matched, 0 missing, 0 different")
    return run
}
