import AppKit

/// A two-row page of search results. The first request stays in flight until
/// Preview, so the order of replies is independent of either driver's speed.
@MainActor
final class DirectoryPane: NSViewController, NSSearchFieldDelegate, NSTableViewDataSource, NSTableViewDelegate
{
    static let size = NSSize(width: 486, height: 356)
    private struct Contact {
        var id: String
        let name: String
        let account: String
    }
    private struct Reply {
        let number: Int
        let query: String
        let page: [Contact]
        var description: String { "\(number) \(query)" }
    }
    private let directory = [
        Contact(id: "C2", name: "Aaron", account: "Home"),
        Contact(id: "Z9", name: "Amy", account: "Work"),
        Contact(id: "P4", name: "Alex", account: "Home"),
        Contact(id: "T7", name: "Alex", account: "Work"),
    ]
    private let fault: Fault
    private let search = NSSearchField()
    private let table = NSTableView()
    private let status = NSTextField(labelWithString: "Ready")
    private let requests = NSTextField(labelWithString: "No requests")
    private let delivery = NSTextField(labelWithString: "Waiting")
    private let completed = NSTextField(labelWithString: "0")
    private let preview = NSTextField(labelWithString: "No preview")
    private let outcome = NSTextField(labelWithString: "No contact opened")
    private let pointer = NSTextField(labelWithString: "0")
    private var issued: [String] = []
    private var received: [String] = []
    private var pending: Reply?
    private var contacts: [Contact] = []
    private var opens = 0

    init(fault: Fault) {
        self.fault = fault
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { nil }

    override func loadView() {
        let root = NSView(frame: NSRect(origin: .zero, size: Self.size))
        search.frame = NSRect(x: 24, y: 302, width: 438, height: 28)
        search.setAccessibilityLabel("Find contact")
        search.delegate = self
        root.addSubview(search)

        let scroll = NSScrollView(frame: NSRect(x: 24, y: 152, width: 438, height: 90))
        scroll.setAccessibilityLabel("Contacts viewport")
        table.frame = scroll.bounds
        table.headerView = nil
        table.rowHeight = 28
        table.setAccessibilityLabel("Contacts")
        for key in ["name", "account"] {
            let column = NSTableColumn(identifier: .init(key))
            column.width = 180
            table.addTableColumn(column)
        }
        table.dataSource = self
        table.delegate = self
        scroll.documentView = table
        root.addSubview(scroll)

        for (field, id, x, y, width) in [
            (requests, "requests", 24, 260, 186), (delivery, "delivery", 224, 260, 170),
            (completed, "completed", 420, 260, 40), (status, "status", 24, 116, 380),
            (preview, "preview", 24, 76, 180), (outcome, "opened", 224, 76, 224),
            (pointer, "pointer", 420, 30, 40),
        ] {
            field.frame = NSRect(x: x, y: y, width: width, height: 24)
            field.setAccessibilityIdentifier(id)
            root.addSubview(field)
        }
        let inspect = NSButton(title: "Preview contact", target: self, action: #selector(inspectContact))
        inspect.frame = NSRect(x: 20, y: 24, width: 174, height: 36)
        root.addSubview(inspect)
        let open = CountedButton(title: "Open contact", target: self, action: #selector(openContact))
        open.frame = NSRect(x: 220, y: 24, width: 174, height: 36)
        open.counter = pointer
        root.addSubview(open)
        for button in [inspect, open] { button.setAccessibilityLabel(button.title) }
        view = root
    }

    func numberOfRows(in tableView: NSTableView) -> Int { contacts.count }

    func tableView(_ tableView: NSTableView, viewFor column: NSTableColumn?, row: Int) -> NSView? {
        let item = contacts[row]
        return NSTextField(labelWithString: column?.identifier.rawValue == "name" ? item.name : item.account)
    }

    func controlTextDidChange(_ notification: Notification) {
        let query = search.stringValue
        let hits = directory.filter { $0.name.lowercased().hasPrefix(query.lowercased()) }
        let reply = Reply(number: issued.count + 1, query: query, page: Array(hits.prefix(2)))
        issued.append(reply.description)
        requests.stringValue = issued.joined(separator: ", ")
        status.stringValue = "Searching " + query
        if reply.number == 1 {
            pending = reply
        } else {
            enqueue(reply)
        }
    }

    private func enqueue(_ reply: Reply) {
        DispatchQueue.main.async { [weak self] in self?.receive(reply) }
    }

    private func receive(_ reply: Reply) {
        let current = reply.number == issued.count
        let selected = table.selectedRow
        if current || fault == .lateContactList {
            contacts = reply.page
            table.reloadData()
            let row = current ? 0 : selected
            if contacts.indices.contains(row) {
                table.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
            }
        } else if fault == .staleContactID, contacts.indices.contains(selected),
            reply.page.indices.contains(selected)
        {
            contacts[selected].id = reply.page[selected].id
        } else if fault == .resetContactSelection {
            table.deselectAll(nil)
        }
        if current || fault == .lateContactList || fault == .staleContactStatus {
            status.stringValue = "\(reply.page.count) for \(reply.query)"
        }
        received.append(reply.description)
        delivery.stringValue = received.joined(separator: ", ")
        completed.integerValue = received.count
    }

    @objc private func inspectContact() {
        let row = fault == .previewFirstContact ? 0 : table.selectedRow
        if contacts.indices.contains(row) { preview.stringValue = "Preview " + contacts[row].id }
        if let pending {
            self.pending = nil
            enqueue(pending)
        }
    }

    @objc private func openContact() {
        openSelection()
        if fault == .duplicateContactOpen { openSelection() }
    }

    private func openSelection() {
        let row = table.selectedRow
        guard contacts.indices.contains(row) else {
            outcome.stringValue = "No selection"
            return
        }
        opens += 1
        outcome.stringValue = "Opened \(opens) \(contacts[row].id)"
    }
}
