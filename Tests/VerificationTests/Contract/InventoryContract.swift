// End and Home should change the viewport while preserving the chosen ID.
// The last row released by Shift-Up stays unselected when shipping.
func expectedInventory(_ fault: Fault) -> Run {
    var run = Run(fault: fault)
    run.record("inventory.count", "1")
    run.record("ship.count", "1")
    run.record("ship.before", "No shipment")
    let top = "P100 P101 P102 P103 P104"
    let bottom = "P116 P117 P118 P119 P120"
    let first = "P100 Spare 5"

    func scroll(_ step: String, atTop: Bool) {
        run.record(step + ".rows", "21")
        run.record(step + ".selection", "0")
        run.record(step + ".visibleSelection", atTop ? first : "none")
        run.record(step + ".badge", "P100")
        run.record(step + ".viewport", atTop ? top : bottom)
    }
    scroll("start", atTop: true)
    scroll("end", atTop: fault == .lostInventoryEnd)
    scroll("home", atTop: fault != .lostInventoryHome)

    let wrong = fault == .wrongTypeMatch
    let limited = fault == .lostInventoryRange
    let indexes = wrong ? ["14", "15", "16"] : ["10", "11", "12"]
    let ids = wrong ? ["P114", "P115", "P116"] : ["P110", "P111", "P112"]
    let names = wrong ? ["Spare", "Spare", "Spare"] : ["Zephyr", "Spare", "Spare"]
    func observe(_ step: String, count: Int, stock: [Int] = [5, 5, 5]) {
        let rows = (0..<count).map { "\(ids[$0]) \(names[$0]) \(stock[$0])" }
        run.record(step + ".rows", "21")
        run.record(step + ".selection", indexes.prefix(count).joined(separator: ","))
        run.record(step + ".visibleSelection", rows.joined(separator: " | "))
        let shown = fault == .stalePartBadge ? 1 : count
        run.record(step + ".badge", ids.prefix(shown).joined(separator: " "))
    }
    observe("typed", count: 1)
    observe("range", count: 2)
    observe("extended", count: limited ? 2 : 3)
    observe("contracted", count: limited ? 1 : 2)
    let number = fault == .duplicateShipment ? 2 : 1
    let shipment = limited || fault == .firstPartOnly ? "P110" : (wrong ? "P114 P115" : "P110 P111")
    run.record("ship.receipt", "Shipped \(number) \(shipment)")
    let stock: [Int] =
        switch fault {
        case .staleStock: [5, 5]
        case .firstPartOnly: [4, 5]
        case .duplicateShipment: [3, 3]
        default: [4, 4]
        }
    observe("after", count: limited ? 1 : 2, stock: stock)
    return run
}
