import AppKit

/// The visible rows, selection badge and shipped records can disagree.
@MainActor
final class InventoryPane: NSViewController, NSTableViewDelegate, NSTableViewDataSource {
    static let size = NSSize(width: 460, height: 324)
    private let table = PartsTable()
    private let badge = NSTextField(labelWithString: "No selection")
    private let pointer = NSTextField(labelWithString: "0")
    private let receipt = NSTextField(labelWithString: "No shipment")
    private let fault: Fault
    private var stock = Array(repeating: 5, count: 21)
    private var batches = 0

    init(fault: Fault) {
        self.fault = fault
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { nil }

    override func loadView() {
        let root = NSView(frame: NSRect(origin: .zero, size: Self.size))
        // Five 26-point rows plus AppKit's top and bottom content margins.
        let scroll = NSScrollView(frame: NSRect(x: 24, y: 160, width: 412, height: 140))
        scroll.setAccessibilityLabel("Stock viewport")
        table.frame = scroll.bounds
        table.fault = fault
        table.setAccessibilityLabel("Parts")
        table.headerView = nil
        table.intercellSpacing = .zero
        table.rowHeight = 26
        table.allowsMultipleSelection = true
        table.allowsTypeSelect = true
        for key in ["part", "title", "stock"] {
            let column = NSTableColumn(identifier: .init(key))
            column.width = 130
            column.isEditable = false
            table.addTableColumn(column)
        }
        table.dataSource = self
        table.delegate = self
        scroll.documentView = table
        root.addSubview(scroll)
        let ship = CountedButton(title: "Ship parts", target: self, action: #selector(shipParts))
        ship.setAccessibilityLabel("Ship parts")
        ship.counter = pointer
        ship.frame = NSRect(x: 20, y: 84, width: 150, height: 36)
        root.addSubview(ship)
        for (label, id, y) in [(badge, "badge", 128), (receipt, "receipt", 52), (pointer, "pointer", 20)] {
            label.frame = NSRect(x: 24, y: y, width: 412, height: 24)
            label.setAccessibilityIdentifier(id)
            root.addSubview(label)
        }
        view = root
        table.reloadData()
        table.selectRowIndexes([0], byExtendingSelection: false)
    }

    private func part(_ index: Int) -> String { "P\(100 + index)" }
    private func name(_ index: Int) -> String { index == 10 ? "Zephyr" : "Spare" }

    func numberOfRows(in tableView: NSTableView) -> Int { stock.count }

    func tableView(_ tableView: NSTableView, typeSelectStringFor column: NSTableColumn?, row: Int) -> String?
    {
        if fault == .wrongTypeMatch { return row == 14 ? "Zephyr" : "Spare" }
        return name(row)
    }

    func tableView(_ tableView: NSTableView, viewFor column: NSTableColumn?, row: Int) -> NSView? {
        guard let id = column?.identifier else { return nil }
        let cell =
            tableView.makeView(withIdentifier: id, owner: nil) as? NSTextField
            ?? NSTextField(labelWithString: "")
        cell.identifier = id
        switch id.rawValue {
        case "part": cell.stringValue = part(row)
        case "title": cell.stringValue = name(row)
        default: cell.stringValue = String(stock[row])
        }
        return cell
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        let selected = table.selectedRowIndexes
        guard fault != .stalePartBadge || selected.count == 1 else { return }
        badge.stringValue = selected.map(part).joined(separator: " ")
    }

    @objc private func shipParts() {
        let selected = table.selectedRowIndexes
        guard let first = selected.first else { return }
        let rows = fault == .firstPartOnly ? IndexSet(integer: first) : selected
        ship(rows)
        if fault == .duplicateShipment { ship(rows) }
        table.reloadData(forRowIndexes: rows, columnIndexes: [2])
    }

    private func ship(_ rows: IndexSet) {
        batches += 1
        if fault != .staleStock {
            for row in rows { stock[row] -= 1 }
        }
        receipt.stringValue = "Shipped \(batches) " + rows.map(part).joined(separator: " ")
    }
}

private final class PartsTable: NSTableView {
    var fault: Fault?
    private var extensions = 0

    override func keyDown(with event: NSEvent) {
        if fault == .lostInventoryEnd, event.keyCode == 119 { return }
        if fault == .lostInventoryHome, event.keyCode == 115 { return }
        if event.keyCode == 125, event.modifierFlags.contains(.shift) {
            extensions += 1
            if fault == .lostInventoryRange, extensions == 2 { return }
        }
        super.keyDown(with: event)
    }
}
