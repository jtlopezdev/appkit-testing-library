import AppKit

/// A label editor with a live unit preview. The active text system publishes
/// its selection and change notifications independently of the saved label.
@MainActor
final class LabelPane: NSViewController, NSTextFieldDelegate, NSTextViewDelegate {
    static let size = NSSize(width: 504, height: 492)
    private let sender = SenderField(string: "seed")
    private let route = NSTextField(string: "A🌙🌙A")
    private let unit = NSTextField(string: "7B")
    private let code = NSTextField(string: "e\u{301}e\u{301}")
    private let note = LabelNote()
    private let position = NSTextField(labelWithString: "No selection")
    private let preview = NSTextField(labelWithString: "Unit 7B")
    private let edits = NSTextField(labelWithString: "0")
    private let noteEdits = NSTextField(labelWithString: "0")
    private let pointer = NSTextField(labelWithString: "0")
    private let windowDowns = NSTextField(labelWithString: "0")
    private let receipt = NSTextField(labelWithString: "No label")
    private let fault: Fault
    private var labels = 0

    init(fault: Fault) {
        self.fault = fault
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { nil }

    override func loadView() {
        let root = NSView(frame: NSRect(origin: .zero, size: Self.size))
        let fields: [(NSTextField, String, NSTextAlignment, Int)] = [
            (sender, "Sender", fault == .prependSender ? .right : .left, 438),
            (route, "Route", fault == .appendRoute ? .left : .center, 396),
            (unit, "Unit", fault == .appendUnit ? .left : .right, 354),
            (code, "Code", .center, 312),
        ]
        for (field, name, alignment, y) in fields {
            let title = NSTextField(labelWithString: name)
            title.frame = NSRect(x: 24, y: y, width: 94, height: 26)
            root.addSubview(title)
            field.setAccessibilityLabel(name)
            field.frame = NSRect(x: 124, y: y, width: 332, height: 28)
            field.alignment = alignment
            field.font = .monospacedSystemFont(ofSize: 16, weight: .regular)
            field.delegate = self
            root.addSubview(field)
        }
        note.frame = NSRect(x: 124, y: 236, width: 332, height: 57)
        note.setAccessibilityLabel("Note")
        note.isRichText = false
        note.isVerticallyResizable = false
        note.textContainer?.widthTracksTextView = true
        note.isAutomaticSpellingCorrectionEnabled = false
        note.isAutomaticTextReplacementEnabled = false
        note.font = .monospacedSystemFont(ofSize: 16, weight: .regular)
        note.string = "one\nab🌙🌙cd\nend"
        note.alignment = .center
        note.selectFirstLineOnly = fault == .shortLabelSelection
        note.delegate = self
        root.addSubview(note)
        let create = CountedButton(title: "Create label", target: self, action: #selector(createLabel))
        create.counter = pointer
        create.setAccessibilityLabel("Create label")
        create.frame = NSRect(x: 20, y: 180, width: 156, height: 36)
        root.addSubview(create)
        for (label, id, x, y) in [
            (preview, "preview", 202, 186), (position, "position", 24, 142),
            (edits, "edits", 176, 142), (noteEdits, "noteEdits", 326, 142),
            (pointer, "pointer", 24, 110), (windowDowns, "windowDowns", 176, 110),
            (note.commands, "commands", 326, 110), (sender.overrides, "overrides", 24, 78),
            (note.intercepts, "intercepts", 176, 78), (receipt, "receipt", 24, 28),
        ] {
            label.setAccessibilityIdentifier(id)
            label.frame = NSRect(x: x, y: y, width: label === receipt ? 456 : 134, height: 24)
            root.addSubview(label)
        }
        view = root
        NotificationCenter.default.addObserver(
            self, selector: #selector(selectionChanged), name: NSTextView.didChangeSelectionNotification,
            object: nil)
    }

    func recordWindowDown() { windowDowns.integerValue += 1 }

    @objc private func selectionChanged(_ notification: Notification) {
        guard let editor = notification.object as? NSTextView,
            editor === note || [sender, route, unit, code].contains(where: { $0.currentEditor() === editor })
        else { return }
        let range = editor.selectedRange()
        position.stringValue = "\(range.location)+\(range.length)"
    }

    func controlTextDidChange(_ notification: Notification) {
        edits.integerValue += 1
        if fault != .staleUnitPreview, let editor = unit.currentEditor() {
            preview.stringValue = "Unit \(editor.string)"
        }
    }

    func textView(
        _ textView: NSTextView, shouldChangeTextIn affectedCharRange: NSRange, replacementString: String?
    ) -> Bool {
        fault != .vetoedLabelMark || replacementString != "!"
    }

    func textDidChange(_ notification: Notification) { noteEdits.integerValue += 1 }

    @objc private func createLabel() {
        labels += fault == .duplicateLabel ? 2 : 1
        let address = fault == .oldLabelUnit ? "7B" : unit.stringValue
        let barcode =
            fault == .normalizedLabelCode
            ? code.stringValue.precomposedStringWithCanonicalMapping : code.stringValue
        let comment = note.string.replacingOccurrences(of: "\n", with: "/")
        receipt.stringValue =
            "Label \(labels) \(sender.stringValue) | \(route.stringValue) | \(address) | \(barcode) | \(comment)"
        sender.overrideClick = true
        note.interceptShortcut = true
    }
}

// After creating the label, break both routes independently. Neither override
// should affect a caller asking the editor directly for a caret or Select All.
private final class SenderField: NSTextField {
    let overrides = NSTextField(labelWithString: "0")
    var overrideClick = false

    override func mouseDown(with event: NSEvent) {
        super.mouseDown(with: event)
        if overrideClick {
            overrides.integerValue += 1
            currentEditor()?.selectAll(nil)
        }
    }
}

private final class LabelNote: NSTextView {
    let commands = NSTextField(labelWithString: "0")
    let intercepts = NSTextField(labelWithString: "0")
    var selectFirstLineOnly = false
    var interceptShortcut = false

    override func selectAll(_ sender: Any?) {
        commands.integerValue += 1
        if selectFirstLineOnly {
            setSelectedRange(NSRange(location: 0, length: 3))
        } else {
            super.selectAll(sender)
        }
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if interceptShortcut, event.modifierFlags.contains(.command), event.charactersIgnoringModifiers == "a"
        {
            intercepts.integerValue += 1
            return true
        }
        return super.performKeyEquivalent(with: event)
    }
}
