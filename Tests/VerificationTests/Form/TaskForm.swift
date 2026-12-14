import AppKit

/// The same controller is compiled into the quiet tests and the standalone app.
/// All defects are injected here. Neither driver chooses an outcome by fault.
@MainActor
final class TaskForm: NSViewController, NSTextFieldDelegate {
    static let size = NSSize(width: 480, height: 380)

    private let fault: Fault
    private let task = NSTextField(string: "")
    private let notes = NSTextField(string: "")
    private let pin = CountedButton(checkboxWithTitle: "Pin", target: nil, action: nil)
    private let pinPointer = NSTextField(labelWithString: "0")
    private let pointer = NSTextField(labelWithString: "0")
    private let feedback = NSTextField(labelWithString: "Ready")
    private var edits = 0
    private var submissions = 0

    init(fault: Fault) {
        self.fault = fault
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { nil }

    override func loadView() {
        let content = NSView(frame: NSRect(origin: .zero, size: Self.size))
        let root = NSView(frame: NSRect(x: 0, y: 110, width: 480, height: 270))
        content.addSubview(root)
        let scroll = NSTextView.scrollableTextView()
        scroll.frame = NSRect(x: 24, y: 14, width: 432, height: 90)
        let editor = scroll.documentView as? NSTextView
        editor?.setAccessibilityLabel("Details")
        editor?.isRichText = false
        editor?.isAutomaticSpellingCorrectionEnabled = false
        content.addSubview(scroll)
        let title = NSTextField(labelWithString: "Add a task")
        title.font = .boldSystemFont(ofSize: 19)
        title.frame = NSRect(x: 24, y: 218, width: 256, height: 28)
        root.addSubview(title)

        for (field, label, y) in [(task, "Task", 178), (notes, "Notes", 138)] {
            field.frame = NSRect(x: 24, y: y, width: 432, height: 28)
            field.placeholderString = "Enter \(label.lowercased())"
            // The form measures literal edits followed by a click. Other
            // windows can still appear when completion is disabled.
            field.isAutomaticTextCompletionEnabled = false
            field.setAccessibilityLabel(label)
            root.addSubview(field)
        }
        task.delegate = self
        task.nextKeyView = notes
        notes.nextKeyView = task
        pin.sizeToFit()
        pin.setFrameOrigin(NSPoint(x: 24, y: 101))
        if fault == .missedCenter {
            pin.frame = NSRect(x: 24, y: 98, width: 100, height: 26)
        }
        pinPointer.setAccessibilityIdentifier("pinPointer")
        pinPointer.frame = NSRect(x: 430, y: 60, width: 26, height: 24)
        root.addSubview(pinPointer)
        pin.counter = pinPointer
        pin.target = self
        pin.action = #selector(toggle)
        root.addSubview(pin)

        let witness = NSTextField(labelWithString: "Add mouse-downs")
        witness.frame = NSRect(x: 280, y: 94, width: 140, height: 24)
        root.addSubview(witness)
        pointer.setAccessibilityIdentifier("pointer")
        pointer.frame = NSRect(x: 430, y: 94, width: 26, height: 24)
        root.addSubview(pointer)

        // Keep the click above the panel observed below Task after Delete.
        let submit = submitButton(x: 306, y: 214)
        submit.setAccessibilityIdentifier("submit")
        if fault == .wrongRole { submit.setButtonType(.switch) }
        submit.setAccessibilityLabel(fault == .renamed ? "Post" : "Add task")
        submit.isHidden = fault == .hidden
        submit.isEnabled = fault != .disabled
        root.addSubview(submit)
        if fault == .duplicate { root.addSubview(submitButton(x: 24, y: 52)) }

        feedback.setAccessibilityIdentifier("feedback")
        feedback.frame = NSRect(x: 24, y: 14, width: 432, height: 24)
        root.addSubview(feedback)
        view = content
    }

    private func submitButton(x: CGFloat, y: CGFloat) -> NSButton {
        let button = SubmitButton(title: "Add", target: self, action: #selector(add))
        button.counter = pointer
        button.frame = NSRect(x: x, y: y, width: 150, height: 34)
        button.setAccessibilityLabel("Add task")
        return button
    }

    func controlTextDidChange(_ obj: Notification) {
        edits += 1
        if fault == .staleEditFeedback && edits == 6 { return }
        feedback.stringValue = "Edited \(edits)"
    }

    @objc private func toggle() {
        feedback.stringValue = "Toggled"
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

/// A second copy of the hidden run must never be accepted as visible evidence.
private final class SubmitButton: NSButton {
    weak var counter: NSTextField?
    private var mouseDowns = 0

    override func mouseDown(with event: NSEvent) {
        mouseDowns += 1
        counter?.stringValue = String(mouseDowns)
        super.mouseDown(with: event)
    }
}
