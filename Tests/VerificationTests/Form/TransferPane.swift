import AppKit

/// A selection spanning multiple rows gets queued for a particular folder.
/// No file, service or pasteboard is involved. Both controls use AppKit's
/// keyboard handling, including scrolling, range selection and disclosure.
@MainActor
final class TransferPane: NSViewController, NSTableViewDataSource, NSTableViewDelegate {
    static let size = NSSize(width: 628, height: 364)
    private let identifiers = [
        "L5", "G4", "B6", "R3", "P7", "T2", "F3", "V4", "J7", "M9",
        "E5", "H3", "K7", "C6", "N2", "X4", "W5", "S8", "Y4", "Z3",
    ]
    private let documents = NSTableView()
    private let folders: TransferFolders
    private let count = NSTextField(labelWithString: "")
    private let result = NSTextField(labelWithString: "Not queued")
    private let pointer = NSTextField(labelWithString: "0")
    private let fault: Fault
    private var batches = 0

    init(fault: Fault) {
        self.fault = fault
        folders = TransferFolders(blocked: fault == .blockedExpansion)
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { nil }

    override func loadView() {
        let root = NSView(frame: NSRect(origin: .zero, size: Self.size))
        for (table, label, x) in [
            (documents, "Documents", 24), (folders.outline as NSTableView, "Folders", 324),
        ] {
            let caption = NSTextField(labelWithString: label)
            caption.frame = NSRect(x: x, y: 312, width: 280, height: 24)
            root.addSubview(caption)
            let scroll = NSScrollView(frame: NSRect(x: x, y: 154, width: 280, height: 150))
            scroll.setAccessibilityLabel(label + " viewport")
            table.frame = scroll.bounds
            table.headerView = nil
            table.rowHeight = 28
            table.intercellSpacing = NSSize(width: 2, height: 2)
            table.usesAutomaticRowHeights = false
            table.setAccessibilityLabel(label)
            let column = NSTableColumn(identifier: .init(label))
            column.width = 260
            table.addTableColumn(column)
            if let outline = table as? NSOutlineView { outline.outlineTableColumn = column }
            scroll.documentView = table
            root.addSubview(scroll)
        }
        for (field, identifier, x, y, width) in [
            (count, "selectionCount", 24, 112, 280), (folders.path, "path", 324, 112, 280),
            (result, "result", 24, 28, 550), (pointer, "pointer", 564, 70, 40),
        ] {
            field.frame = NSRect(x: x, y: y, width: width, height: 24)
            field.setAccessibilityIdentifier(identifier)
            root.addSubview(field)
        }
        let button = TransferButton(title: "Queue transfer", target: self, action: #selector(queue))
        button.setAccessibilityLabel("Queue transfer")
        button.counter = pointer
        button.frame = NSRect(x: 24, y: 62, width: 190, height: 34)
        root.addSubview(button)
        view = root
        documents.allowsMultipleSelection = fault != .singleSelection
        documents.dataSource = self
        documents.delegate = self
        folders.outline.dataSource = folders
        folders.outline.delegate = folders
        for table in [documents, folders.outline] {
            table.reloadData()
            table.selectRowIndexes([0], byExtendingSelection: false)
        }
    }

    func numberOfRows(in tableView: NSTableView) -> Int { identifiers.count }

    func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool {
        row != 2 || fault == .unlockedRow
    }

    func tableView(_ tableView: NSTableView, viewFor column: NSTableColumn?, row: Int) -> NSView? {
        let id = NSUserInterfaceItemIdentifier("job")
        let field =
            tableView.makeView(withIdentifier: id, owner: nil) as? NSTextField
            ?? NSTextField(labelWithString: "")
        field.identifier = id
        let number = row == 9 && fault == .wrongDocumentLabel ? 90 : row
        field.stringValue = "Document \(number)"
        return field
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        let selected = documents.selectedRowIndexes.count
        if fault == .staleBatchCount && selected > 1 { return }
        count.stringValue = "\(selected) selected"
    }

    @objc private func queue() {
        enqueue()
        if fault == .doubleQueue { enqueue() }
    }

    private func enqueue() {
        guard let folder = folders.selected else { return }
        let ids = documents.selectedRowIndexes.map { identifiers[$0] }
        let jobs = fault == .queuedFirstOnly ? Array(ids.prefix(1)) : ids
        let destination = fault == .wrongFolder ? folder.lastPathComponent : folder as String
        batches += 1
        result.stringValue = "Queued \(batches) | \(jobs.joined(separator: ",")) | \(destination)"
    }
}

@MainActor
private final class TransferFolders: NSObject, NSOutlineViewDataSource, NSOutlineViewDelegate {
    let outline = NSOutlineView()
    let path = NSTextField(labelWithString: "")
    private let blocked: Bool
    private let work: NSString = "Work"
    private let drafts: NSString = "Drafts"
    private let children: [NSString] = ["Work/Drafts", "Work/Notes"]
    init(blocked: Bool) { self.blocked = blocked }

    var selected: NSString? {
        guard outline.selectedRow >= 0 else { return nil }
        return outline.item(atRow: outline.selectedRow) as? NSString
    }

    func outlineView(_ outlineView: NSOutlineView, isItemExpandable item: Any) -> Bool {
        item as? NSString == work
    }

    func outlineView(_ outlineView: NSOutlineView, shouldExpandItem item: Any) -> Bool { !blocked }

    func outlineView(_ outlineView: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int {
        if item == nil { return 2 }
        return item as? NSString == work ? children.count : 0
    }

    func outlineView(_ outlineView: NSOutlineView, child index: Int, ofItem item: Any?) -> Any {
        if item == nil { return index == 0 ? work : drafts }
        return children[index]
    }

    func outlineView(_ outlineView: NSOutlineView, viewFor column: NSTableColumn?, item: Any) -> NSView? {
        guard let path = item as? NSString else { return nil }
        return NSTextField(labelWithString: path.lastPathComponent)
    }

    func outlineViewSelectionDidChange(_ notification: Notification) {
        path.stringValue = selected as String? ?? "No destination"
    }
}

private final class TransferButton: NSButton {
    weak var counter: NSTextField?
    override func mouseDown(with event: NSEvent) {
        counter?.integerValue += 1
        super.mouseDown(with: event)
    }
}
