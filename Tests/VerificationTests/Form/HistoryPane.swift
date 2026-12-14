import AppKit

@MainActor
final class HistoryPane: NSViewController, NSTextViewDelegate {
    static let size = NSSize(width: 510, height: 422)
    private let caption: NSTextView
    private let omitRefresh: Bool
    private var edits = 0
    private let engine = NSTextField(labelWithString: "")
    private let fault: Fault
    private let history = UndoManager()
    private let current = SaveIndicator("Current", y: 218)
    private let delayed = SaveIndicator("Delayed", y: 146)
    private let preview = NSTextField(labelWithString: "")
    private let position = NSTextField(labelWithString: "0+0")
    private let availability = NSTextField(labelWithString: "Empty")
    private let receipt = NSTextField(labelWithString: "No save")
    private let route = NSTextField(labelWithString: "")
    private let downs = NSTextField(labelWithString: "0")
    private let pointer = NSTextField(labelWithString: "0")
    private let version = NSTextField(labelWithString: "No version")
    private var actions: [String] = []
    private var saves = 0
    private var undos = 0
    private var previews = 0

    var finishedGrouping: Bool { history.groupingLevel == 0 }

    init(fault: Fault, mode: HistoryMode) {
        self.fault = fault
        omitRefresh = mode == .omitRefresh1 || mode == .omitRefresh2
        caption = NSTextView(usingTextLayoutManager: mode == .textKit2 || mode == .omitRefresh2)
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { nil }

    override func loadView() {
        let root = NSView(frame: NSRect(origin: .zero, size: Self.size))
        caption.frame = NSRect(x: 20, y: 350, width: 470, height: 50)
        caption.isRichText = false
        caption.allowsUndo = true
        caption.isAutomaticSpellingCorrectionEnabled = false
        caption.isAutomaticTextReplacementEnabled = false
        caption.setAccessibilityLabel("Caption")
        caption.delegate = self
        for name in [Notification.Name.NSUndoManagerDidUndoChange, .NSUndoManagerDidRedoChange] {
            NotificationCenter.default.addObserver(
                self, selector: #selector(historyChanged), name: name, object: history)
        }
        root.addSubview(caption)
        let undo = NSButton(title: "Undo", target: self, action: #selector(undoCorrection))
        let redo = NSButton(title: "Redo", target: self, action: #selector(redoCorrection))
        let save = CountedButton(title: "Save caption", target: self, action: #selector(store))
        save.counter = pointer
        for (index, button) in [undo, redo, save].enumerated() {
            button.setAccessibilityLabel(button.title)
            button.frame = NSRect(x: 16 + index * 160, y: 300, width: 150, height: 36)
            root.addSubview(button)
        }
        let labels = [
            (preview, "preview"), (position, "position"), (availability, "history"), (receipt, "receipt"),
            (route, "route"), (downs, "downs"), (pointer, "pointer"), (version, "version"),
        ]
        for (index, pair) in labels.enumerated() {
            pair.0.frame = NSRect(x: 20, y: 268 - 26 * index, width: 328, height: 24)
            pair.0.setAccessibilityIdentifier(pair.1)
            root.addSubview(pair.0)
        }
        engine.frame = NSRect(x: 352, y: 271, width: 148, height: 22)
        engine.setAccessibilityIdentifier("engine")
        root.addSubview(engine)
        showEngine()
        if fault == .historyHealthy {
            root.addSubview(current)
            root.addSubview(delayed)
        }
        for (index, name) in ["Original", "Backup"].enumerated() {
            let tile = VersionTile(name, number: index)
            tile.open = { [weak self] source in
                guard let self else { return }
                previews += 1
                version.stringValue = "\(source) \(previews) \(name)"
            }
            root.addSubview(tile)
        }
        view = root
    }

    func recordWindowDown() { downs.integerValue += 1 }

    func undoManager(for view: NSTextView) -> UndoManager? { history }

    func textViewDidChangeSelection(_ notification: Notification) { showPosition() }

    private func showEngine() {
        let number = caption.textLayoutManager == nil ? 1 : 2
        engine.stringValue = "TextKit \(number), \(edits) edits"
    }

    func textDidChange(_ notification: Notification) {
        edits += 1
        showEngine()
        preview.stringValue = "Caption " + caption.string
        showPosition()
        showHistory()
    }

    // In a hidden TextKit 2 editor history can change the text without a
    // textDidChange callback. Keep the missing refresh as a separate probe.
    @objc private func historyChanged(_ note: Notification) {
        if omitRefresh, undos == 1, note.name == .NSUndoManagerDidUndoChange { return }
        preview.stringValue = "Caption " + caption.string
    }

    private func showPosition() {
        let range = caption.selectedRange()
        position.stringValue = "\(range.location)+\(range.length)"
    }

    private func showHistory() {
        var states: [String] = []
        if history.canUndo { states.append("Undo") }
        if history.canRedo { states.append("Redo") }
        availability.stringValue = states.isEmpty ? "Empty" : states.joined(separator: " ")
    }

    private func record(_ sender: Any, _ command: String) {
        let source = sender is NSMenuItem ? "Menu" : (sender is NSButton ? "Button" : "Other")
        actions.append("\(source) \(command)")
        route.stringValue = actions.joined(separator: " ")
    }

    @objc func undoCorrection(_ sender: Any) {
        record(sender, "U")
        undos += 1
        if (undos == 1 && fault == .skippedUndo) || (undos == 2 && fault == .lostSecondUndo) { return }
        if history.canUndo { history.undo() }
        if fault == .forgottenHistory { history.removeAllActions() }
        showHistory()
    }

    @objc func redoCorrection(_ sender: Any) {
        record(sender, "R")
        if fault != .skippedRedo, history.canRedo { history.redo() }
        showHistory()
    }

    @objc private func store() {
        save()
        if fault == .duplicateCaption { save() }
        current.saved = true
        current.needsDisplay = true
        // Deliberately omit the second invalidation.
        delayed.saved = true
    }

    private func save() {
        showEngine()
        saves += 1
        let text = fault == .savedOlderCaption ? "cat" : caption.string
        receipt.stringValue = "Saved \(saves) \(text)"
    }
}

private final class VersionTile: NSView {
    var open: ((String) -> Void)?
    private let name: String

    init(_ name: String, number: Int) {
        self.name = name
        super.init(frame: NSRect(x: 20 + 238 * number, y: 20, width: 228, height: 42))
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel(name)
        setAccessibilityEnabled(true)
        let recognizer = NSClickGestureRecognizer(target: self, action: #selector(preview))
        recognizer.numberOfClicksRequired = 2
        recognizer.isEnabled = number == 0
        addGestureRecognizer(recognizer)
    }

    required init?(coder: NSCoder) { nil }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.controlBackgroundColor.setFill()
        bounds.fill()
        let label = NSAttributedString(
            string: "Double-click \(name)",
            attributes: [.font: NSFont.systemFont(ofSize: 14), .foregroundColor: NSColor.labelColor])
        label.draw(at: NSPoint(x: 12, y: 12))
    }

    override func accessibilityPerformPress() -> Bool {
        open?("AX")
        return true
    }

    @objc private func preview() { open?("Double") }
}

private final class SaveIndicator: NSView {
    var saved = false

    init(_ name: String, y: CGFloat) {
        super.init(frame: NSRect(x: 360, y: y, width: 120, height: 46))
        wantsLayer = true
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
        setAccessibilityLabel(name)
    }

    required init?(coder: NSCoder) { nil }

    override func draw(_ dirtyRect: NSRect) {
        let blue = NSColor(srgbRed: 0.08, green: 0.27, blue: 0.72, alpha: 1)
        (saved ? blue : NSColor(white: 0.90, alpha: 1)).setFill()
        bounds.fill()
        let caption = NSAttributedString(
            string: saved ? "Saved" : "Draft",
            attributes: [
                .font: NSFont.systemFont(ofSize: 14), .foregroundColor: saved ? NSColor.white : NSColor.black,
            ])
        caption.draw(at: NSPoint(x: 36, y: 14))
    }
}
