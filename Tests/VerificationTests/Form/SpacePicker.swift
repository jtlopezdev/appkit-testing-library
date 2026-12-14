import AppKit

/// A keyboard-driven picker. Two spaces deliberately share a title. The owner
/// column and the effect of opening a space distinguish the records.
@MainActor
final class SpacePicker: NSViewController, NSSearchFieldDelegate, NSTableViewDataSource, NSTableViewDelegate {
    static let size = NSSize(width: 480, height: 456)
    private struct Space {
        let name: String
        let owner: String
    }
    private let spaces = [
        Space(name: "Beta", owner: "Plans"),
        Space(name: "Atlas", owner: "Personal"),
        Space(name: "Atlas", owner: "Work"),
        Space(name: "Delta", owner: "Inbox"),
        Space(name: "Tools", owner: "Drafts"),
    ]

    private let fault: Fault
    private let field = NSSearchField()
    private let table = NSTableView()
    private let count = NSTextField(labelWithString: "")
    private let outcome = NSTextField(labelWithString: "Ready")
    private let pointer = NSTextField(labelWithString: "0")
    private let clearPointer = NSTextField(labelWithString: "0")
    private var results: [Space] = []
    private var opened = 0

    init(fault: Fault) {
        self.fault = fault
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { nil }

    override func loadView() {
        let root = NSView(frame: NSRect(origin: .zero, size: Self.size))
        field.frame = NSRect(x: 24, y: 342, width: 432, height: 28)
        field.setAccessibilityLabel("Filter spaces")
        field.delegate = self
        root.addSubview(field)
        configureTable(in: root)
        for (label, identifier, x, y, width) in [
            (count, "status", 24, 112, 216), (outcome, "opened", 248, 112, 208),
            (pointer, "pointer", 410, 36, 44),
        ] {
            label.frame = NSRect(x: x, y: y, width: width, height: 24)
            label.setAccessibilityIdentifier(identifier)
            root.addSubview(label)
        }
        configureActions(in: root)
        configureRecentSpace(in: root)
        view = root
        filter()
    }

    private func configureTable(in root: NSView) {
        let scroll = NSScrollView(frame: NSRect(x: 24, y: 148, width: 432, height: 174))
        table.frame = scroll.bounds
        table.headerView = nil
        table.setAccessibilityLabel("Spaces")
        table.rowHeight = 28
        table.usesAlternatingRowBackgroundColors = true
        for name in ["name", "owner"] {
            let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(name))
            column.width = 206
            table.addTableColumn(column)
        }
        table.dataSource = self
        table.delegate = self
        scroll.documentView = table
        root.addSubview(scroll)
    }

    private func configureRecentSpace(in root: NSView) {
        // Same accessible name as the picker action, outside its group.
        let recent = NSView(frame: NSRect(x: 24, y: 394, width: 432, height: 40))
        recent.setAccessibilityElement(true)
        recent.setAccessibilityRole(.group)
        recent.setAccessibilityLabel("Recent space")
        let label = NSTextField(labelWithString: "Recent space · Tools")
        label.frame = NSRect(x: 0, y: 9, width: 240, height: 24)
        recent.addSubview(label)
        let decoy = ActionView(title: "Open space", x: 268)
        decoy.perform = { [weak self] in self?.outcome.stringValue = "Opened recent" }
        recent.addSubview(decoy)
        root.addSubview(recent)
    }

    private func configureActions(in root: NSView) {
        let actions = NSView(frame: NSRect(x: 24, y: 28, width: 370, height: 40))
        actions.setAccessibilityElement(true)
        actions.setAccessibilityRole(.group)
        actions.setAccessibilityLabel("Space actions")
        root.addSubview(actions)

        let open = ActionView(title: "Open space", x: 0)
        open.counter = pointer
        open.perform = { [weak self] in
            self?.open()
            if self?.fault == .doubleActivation { self?.open() }
        }
        actions.addSubview(open)

        // Separate negative control after the paired workflow. Its working
        // accessibility action deliberately masks a broken mouse handler.
        if fault == .pickerHealthy {
            let clear = ActionView(title: "Clear selection", x: 182)
            clear.ignorePointer = true
            clearPointer.frame = NSRect(x: 410, y: 66, width: 44, height: 24)
            clearPointer.setAccessibilityIdentifier("clearPointer")
            root.addSubview(clearPointer)
            clear.counter = clearPointer
            clear.perform = { [weak self] in self?.table.deselectAll(nil) }
            actions.addSubview(clear)
        }
    }

    func numberOfRows(in tableView: NSTableView) -> Int { results.count }

    func tableView(_ tableView: NSTableView, viewFor column: NSTableColumn?, row: Int) -> NSView? {
        let space = results[row]
        let title = column?.identifier.rawValue == "name" ? space.name : space.owner
        return NSTextField(labelWithString: title)
    }

    func controlTextDidChange(_ notification: Notification) { filter() }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
        switch command {
        case #selector(NSResponder.moveDown(_:)): move(1)
        case #selector(NSResponder.moveUp(_:)): move(-1)
        case #selector(NSResponder.insertNewline(_:)): open()
        case #selector(NSResponder.moveLeftAndModifySelection(_:)):
            return fault == .brokenReplacement
        default: return false
        }
        return true
    }

    private var selected: Space? {
        let row = table.selectedRow
        return results.indices.contains(row) ? results[row] : nil
    }

    private func filter() {
        let old = selected
        let query = field.stringValue.lowercased()
        results = spaces.filter { query.isEmpty || $0.name.lowercased().contains(query) }
        table.reloadData()
        if results.isEmpty {
            table.deselectAll(nil)
            if fault != .staleEmptyState { count.stringValue = "No results" }
            return
        }
        count.stringValue = "\(results.count) spaces"
        let index = results.firstIndex { space in
            fault == .lostIdentity ? space.name == old?.name : space.owner == old?.owner
        }
        table.selectRowIndexes(IndexSet(integer: index ?? 0), byExtendingSelection: false)
    }

    private func move(_ distance: Int) {
        guard fault != .ignoredNavigation, !results.isEmpty else { return }
        let next = max(0, min(results.count - 1, table.selectedRow + distance))
        table.selectRowIndexes(IndexSet(integer: next), byExtendingSelection: false)
    }

    private func open() {
        let fallback = fault == .openedWhileEmpty ? spaces.first : nil
        guard let item = selected ?? fallback else { return }
        let first = results.first { $0.name == item.name }
        let destination = fault == .wrongDestination ? first ?? item : item
        opened += 1
        outcome.stringValue = "Opened \(opened) \(destination.owner)"
    }
}

/// Custom NSView with independent AX and pointer entry points.
final class ActionView: NSView {
    var perform: (() -> Void)?
    weak var counter: NSTextField?
    var ignorePointer = false
    private let title: String

    init(title: String, x: CGFloat) {
        self.title = title
        super.init(frame: NSRect(x: x, y: 0, width: 164, height: 40))
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel(title)
        setAccessibilityEnabled(true)
    }

    required init?(coder: NSCoder) { nil }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.controlAccentColor.setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 8, yRadius: 8).fill()
        let text = NSAttributedString(
            string: title,
            attributes: [
                .font: NSFont.systemFont(ofSize: 14, weight: .medium),
                .foregroundColor: NSColor.alternateSelectedControlTextColor,
            ])
        let size = text.size()
        text.draw(at: NSPoint(x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2))
    }

    override func accessibilityPerformPress() -> Bool {
        perform?()
        return true
    }

    override func mouseDown(with event: NSEvent) {
        counter?.integerValue += 1
        if !ignorePointer { perform?() }
    }

    // This button acts on down. End the sequence here without forwarding it.
    override func mouseUp(with event: NSEvent) {}
}
