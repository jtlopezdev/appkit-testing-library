import AppKit

/// An order has two independent gates. Leaving Quantity commits a validated
/// value. Return in Reference stages that value and the current reference.
/// Confirm uses the staged record, even if the editor is still on screen.
@MainActor
final class OrderPane: NSViewController, NSTextFieldDelegate {
    static let size = NSSize(width: 480, height: 486)

    private let quantity = NSTextField(string: "")
    private let reference = NSTextField(string: "draft")
    private let note = NoteField(string: "seed")
    private let suffix = NSTextField(string: "seed")
    private let validation = NSTextField(labelWithString: "Ready")
    private let commit = NSTextField(labelWithString: "No quantity")
    private let review = NSTextField(labelWithString: "Not reviewed")
    private let result = NSTextField(labelWithString: "Pending")
    private let edits = NSTextField(labelWithString: "0/0/0")
    private let pointer = NSTextField(labelWithString: "0")
    private let notePointer = NSTextField(labelWithString: "0")
    private let fault: Fault
    private var editCounts = [0, 0, 0]
    private var units: Int?
    private var staged: (quantity: Int, reference: String)?
    private var commits = 0
    private var reviews = 0
    private var orders = 0

    init(fault: Fault) {
        self.fault = fault
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { nil }

    override func loadView() {
        let root = NSView(frame: NSRect(origin: .zero, size: Self.size))
        for (field, label, y) in [
            (quantity, "Quantity", 430), (reference, "Reference", 388),
            (note, "Note", 346), (suffix, "Suffix", 304),
        ] {
            let title = NSTextField(labelWithString: label)
            title.frame = NSRect(x: 24, y: y, width: 94, height: 26)
            root.addSubview(title)
            field.frame = NSRect(x: 124, y: y, width: 332, height: 28)
            field.setAccessibilityLabel(label)
            root.addSubview(field)
        }
        for field in [quantity, reference, note] { field.delegate = self }
        quantity.nextKeyView = reference
        reference.nextKeyView = note
        note.nextKeyView = suffix
        suffix.nextKeyView = quantity
        quantity.target = self
        quantity.action = #selector(commitQuantity)
        quantity.cell?.sendsActionOnEndEditing = true
        reference.target = self
        reference.action = #selector(stage)
        reference.cell?.sendsActionOnEndEditing = false
        note.counter = notePointer
        let button = ConfirmButton(title: "Confirm", target: self, action: #selector(confirm))
        button.setAccessibilityLabel("Confirm")
        button.frame = NSRect(x: 20, y: 253, width: 140, height: 36)
        button.counter = pointer
        root.addSubview(button)
        for (field, identifier, y) in [
            (validation, "validation", 216), (commit, "commit", 186), (review, "review", 156),
            (result, "result", 126), (edits, "edits", 96), (pointer, "pointer", 66),
            (notePointer, "notePointer", 36),
        ] {
            field.setAccessibilityIdentifier(identifier)
            field.frame = NSRect(x: 24, y: y, width: 432, height: 24)
            root.addSubview(field)
        }
        view = root
    }

    func controlTextDidChange(_ notification: Notification) {
        guard let field = notification.object as? NSTextField,
            let index = [quantity, reference, note].firstIndex(where: { $0 === field })
        else { return }
        editCounts[index] += 1
        edits.stringValue = editCounts.map(String.init).joined(separator: "/")
    }

    func control(_ control: NSControl, textShouldEndEditing fieldEditor: NSText) -> Bool {
        guard control === quantity else { return true }
        guard let value = Int(fieldEditor.string), value > 0 || fault == .acceptedZero else {
            if fault != .silentRejection { validation.stringValue = "Enter a positive quantity" }
            return false
        }
        if fault != .staleValidation { validation.stringValue = "Accepted \(value)" }
        return true
    }

    @objc private func commitQuantity(_ sender: NSTextField) {
        guard fault != .missedCommit, let value = Int(sender.stringValue) else { return }
        units = value
        commits += 1
        commit.stringValue = "Committed \(commits) | \(value)"
    }

    @objc private func stage(_ sender: NSTextField) {
        guard let units else { return }
        let code = fault == .reviewedOldReference ? "draft" : sender.stringValue
        staged = (units, code)
        reviews += 1
        review.stringValue = "Review \(reviews) | \(units) | \(code)"
    }

    @objc private func confirm() {
        guard let staged else {
            result.stringValue = "Not ready"
            return
        }
        place(staged)
        if fault == .doubleOrder { place(staged) }
    }

    private func place(_ record: (quantity: Int, reference: String)) {
        orders += 1
        let count = fault == .wrongQuantity ? 1 : record.quantity
        result.stringValue = "Confirmed \(orders) | \(count) | \(record.reference)"
    }
}

private final class ConfirmButton: NSButton {
    weak var counter: NSTextField?
    override func mouseDown(with event: NSEvent) {
        counter?.integerValue += 1
        super.mouseDown(with: event)
    }
}

private final class NoteField: NSTextField {
    weak var counter: NSTextField?
    override func mouseDown(with event: NSEvent) {
        counter?.integerValue += 1
        super.mouseDown(with: event)
    }
}
