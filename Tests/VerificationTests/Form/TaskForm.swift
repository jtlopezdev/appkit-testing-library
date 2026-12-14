import AppKit

/// The same controller is compiled into the quiet tests and the standalone app.
/// All defects are injected here. Neither driver chooses an outcome by fault.
@MainActor
final class TaskForm: NSViewController, NSTextFieldDelegate {
    static let size = NSSize(width: 480, height: 270)

    private let fault: Fault
    private let task = NSTextField(string: "")
    private let notes = NSTextField(string: "")
    private let pin = NSButton(checkboxWithTitle: "Pin", target: nil, action: nil)
    private let feedback = NSTextField(labelWithString: "Ready")
    private var edits = 0
    private var submissions = 0

    init(fault: Fault) {
        self.fault = fault
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { nil }

    override func loadView() {
        let root = NSView(frame: NSRect(origin: .zero, size: Self.size))
        let title = NSTextField(labelWithString: "Add a task")
        title.font = .boldSystemFont(ofSize: 19)
        title.frame = NSRect(x: 24, y: 218, width: 400, height: 28)
        root.addSubview(title)

        for (field, label, y) in [(task, "Task", 178), (notes, "Notes", 138)] {
            field.frame = NSRect(x: 24, y: y, width: 432, height: 28)
            field.placeholderString = "Enter \(label.lowercased())"
            field.setAccessibilityLabel(label)
            root.addSubview(field)
        }
        task.delegate = self
        pin.frame = NSRect(x: 24, y: 98, width: 100, height: 26)
        pin.target = self
        pin.action = #selector(toggle)
        root.addSubview(pin)

        let submit = submitButton(x: 24)
        submit.setAccessibilityIdentifier("submit")
        if fault == .wrongRole { submit.setButtonType(.switch) }
        submit.setAccessibilityLabel(fault == .renamed ? "Post" : "Add task")
        submit.isHidden = fault == .hidden
        submit.isEnabled = fault != .disabled
        root.addSubview(submit)
        if fault == .duplicate { root.addSubview(submitButton(x: 200)) }

        feedback.setAccessibilityIdentifier("feedback")
        feedback.frame = NSRect(x: 24, y: 14, width: 432, height: 24)
        root.addSubview(feedback)
        view = root
    }

    private func submitButton(x: CGFloat) -> NSButton {
        let button = NSButton(title: "Add", target: self, action: #selector(add))
        button.frame = NSRect(x: x, y: 52, width: 150, height: 34)
        button.setAccessibilityLabel("Add task")
        return button
    }

    func controlTextDidChange(_ obj: Notification) {
        edits += 1
        if fault == .lostEdit && edits == 6 { return }
        feedback.stringValue = "Edited \(edits)"
    }

    @objc private func toggle() {
        if fault == .resetToggle { pin.state = .off }
    }

    @objc private func add() {
        if fault != .ignoredSubmit { save() }
        if fault == .doubleSubmit { save() }
        let destination = fault == .wrongFocus ? task : notes
        destination.selectText(nil)
    }

    private func save() {
        submissions += 1
        let priority = pin.state == .on ? "pinned" : "plain"
        feedback.stringValue = "Added \(submissions) \(task.stringValue) \(priority)"
    }
}
