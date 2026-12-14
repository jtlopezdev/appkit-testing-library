// The edited strings, committed display and bound values are distinct.
// Never ask the fixture's formatter to compute the expected values.
func expectedEstimate(_ fault: Fault) -> Run {
    var run = Run(fault: fault)
    run.record("base.count", "1")
    run.record("fee.count", "1")
    run.record("base.initial", fault == .missingGrouping ? "1234.50" : "1,234.50")
    run.record("fee.initial", "10,50")
    run.record("initial.cents", "123450 | 1050")
    run.record("initial.total", "Total 124500")
    run.record("base.caret", fault == .missingGrouping ? "7+0" : "8+0")
    run.record("base.selection", fault == .missingGrouping ? "0+7" : "0+8")
    for (step, text, cents) in [
        ("first", "2", 200), ("second", "25", 2500), ("third", "250", 25000),
        ("whole", "2500", 250000), ("point", "2500.", 250000),
        ("tenths", "2500.9", 250090), ("complete", "2500.90", 250090),
    ] {
        run.record("base.\(step).text", text)
        run.record("base.\(step).position", "\(text.count)+0")
        run.record("base.\(step).cents", "\(fault == .lateBase ? 123450 : cents) | 1050")
    }
    run.record("base.committed", fault == .missingGrouping ? "2500.90" : "2,500.90")
    run.record("tab.cents", "250090 | 1050")
    run.record("tab.total", fault == .staleTotal ? "Total 124500" : "Total 251140")
    run.record("fee.selection", "0+5")
    for (step, text, cents) in [
        ("first", "1", 100), ("whole", "12", 1200), ("point", "12,", 1200),
        ("tenths", "12,7", 1270), ("complete", "12,75", 1275),
    ] {
        run.record("fee.\(step).text", text)
        run.record("fee.\(step).position", "\(text.count)+0")
        run.record("fee.\(step).cents", "250090 | \(fault == .earlyFee ? cents : 1050)")
    }
    run.record("fee.committed", "12,75")
    run.record("back.selection", fault == .missingGrouping ? "0+7" : "0+8")
    run.record("back.cents", "250090 | 1275")
    run.record("back.total", fault == .staleTotal ? "Total 124500" : "Total 251365")
    run.record("estimate.before", "No estimate")
    let receipt: String =
        switch fault {
        case .duplicateEstimate: "Estimate 2 | 250090 + 1275 = 251365"
        case .wrongBase: "Estimate 1 | 123450 + 1275 = 124725"
        case .wrongFee: "Estimate 1 | 250090 + 1050 = 251140"
        default: "Estimate 1 | 250090 + 1275 = 251365"
        }
    run.record("estimate.receipt", receipt)
    return run
}
