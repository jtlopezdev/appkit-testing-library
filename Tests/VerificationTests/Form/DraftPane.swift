import AppKit

/// The status area shows what was selected, which edits ran and which draft
/// was persisted. It reads the native editor, independent of AXSelectedText.
@MainActor
final class DraftPane: NSViewController, NSTextViewDelegate {
    static let size = NSSize(width: 540, height: 388)

    private let field = DraftView()
    private let lastSaved = NSTextField(labelWithString: "Unsaved")
    private let selection = NSTextField(labelWithString: "No selection")
    private let edits = NSTextField(labelWithString: "0")
    private let pointer = NSTextField(labelWithString: "0")
    private let keys = NSTextField(labelWithString: "")
    private let fault: Fault
    private let initial = "A🌙e\u{301}!"
    private var saves = 0

    init(fault: Fault) {
        self.fault = fault
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { nil }

    override func loadView() {
        let root = NSView(frame: NSRect(origin: .zero, size: Self.size))
        field.frame = NSRect(x: 24, y: 236, width: 492, height: 110)
        field.setAccessibilityLabel("Draft")
        field.isRichText = false
        field.isAutomaticSpellingCorrectionEnabled = false
        field.isAutomaticTextReplacementEnabled = false
        field.font = .systemFont(ofSize: 17)
        field.string = initial
        field.fault = fault
        field.changed = { [weak self] in self?.refresh() }
        field.delegate = self
        root.addSubview(field)
        let save = SaveDraftButton(title: "Save draft", target: self, action: #selector(saveDraft))
        save.counter = pointer
        save.setAccessibilityLabel("Save draft")
        save.frame = NSRect(x: 24, y: 182, width: 180, height: 36)
        root.addSubview(save)
        for (field, identifier, y) in [
            (selection, "selection", 148), (edits, "edits", 120), (lastSaved, "saved", 92),
            (pointer, "pointer", 64), (keys, "keys", 24),
        ] {
            field.setAccessibilityIdentifier(identifier)
            field.frame = NSRect(x: 24, y: y, width: 492, height: 24)
            root.addSubview(field)
        }
        view = root
    }

    func textView(
        _ textView: NSTextView, shouldChangeTextIn affectedCharRange: NSRange,
        replacementString: String?
    ) -> Bool {
        fault != .vetoedReplacement || replacementString != "B"
    }

    func textDidChange(_ notification: Notification) { edits.integerValue += 1 }

    private func refresh() {
        let range = field.selectedRange()
        let text = (field.string as NSString).substring(with: range)
        selection.stringValue = "\(range.location)+\(range.length) [\(text)]"
        keys.stringValue = field.events.joined(separator: " ")
    }

    @objc private func saveDraft() {
        saves += 1
        let value = fault == .savedOldDraft ? initial : field.string
        lastSaved.stringValue = "Saved \(saves) \(value)"
    }
}

private final class SaveDraftButton: NSButton {
    weak var counter: NSTextField?
    override func mouseDown(with event: NSEvent) {
        counter?.integerValue += 1
        super.mouseDown(with: event)
    }
}

private final class DraftView: NSTextView {
    var fault: Fault?
    var changed: (() -> Void)?
    private(set) var events: [String] = []
    private var swallowed = false

    override func keyDown(with event: NSEvent) {
        defer { changed?() }
        events.append(signature(event))
        if fault == .shortSelection, !swallowed, event.keyCode == 123, event.modifierFlags.contains(.shift) {
            swallowed = true
            return
        }
        if fault == .ignoredForwardDelete && event.keyCode == 117 { return }
        if fault == .lostWordSelection && event.modifierFlags.contains([.shift, .option]) { return }
        super.keyDown(with: event)
    }

    private func signature(_ event: NSEvent) -> String {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask).rawValue >> 16
        let characters = event.characters?.utf16.map(String.init).joined(separator: "+") ?? "-"
        let ignoring = event.charactersIgnoringModifiers?.utf16.map(String.init).joined(separator: "+") ?? "-"
        return "\(event.keyCode)/\(flags)/\(characters)/\(ignoring)"
    }
}
