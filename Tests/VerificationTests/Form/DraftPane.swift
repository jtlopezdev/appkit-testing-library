import AppKit

/// The status area shows what was selected, which edits ran and which draft
/// was persisted. It reads the native editor, independent of AXSelectedText.
@MainActor
final class DraftPane: NSViewController, NSTextViewDelegate {
    static let size = NSSize(width: 540, height: 478)

    private let field = DraftView()
    private let lastSaved = NSTextField(labelWithString: "Unsaved")
    private let selection = NSTextField(labelWithString: "No selection")
    private let edits = NSTextField(labelWithString: "0")
    private let pointer = NSTextField(labelWithString: "0")
    private let keys = NSTextField(labelWithString: "")
    private let shortcut = NSTextField(labelWithString: "No shortcut")
    private let review = NSTextField(labelWithString: "No review")
    private let route = NSTextField(labelWithString: "0 responder, 0 menu")
    private let fault: Fault
    private let initial = "A🌙e\u{301}!"
    private var saves = 0
    private var reviews = 0
    private var responderCalls = 0
    private var menuCalls = 0

    init(fault: Fault) {
        self.fault = fault
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { nil }

    override func loadView() {
        let root = NSView(frame: NSRect(origin: .zero, size: Self.size))
        field.frame = NSRect(x: 24, y: 326, width: 492, height: 110)
        field.setAccessibilityLabel("Draft")
        field.isRichText = false
        field.isAutomaticSpellingCorrectionEnabled = false
        field.isAutomaticTextReplacementEnabled = false
        field.font = .systemFont(ofSize: 17)
        field.string = initial
        field.fault = fault
        let windows = InputWindows(in: root, y: 2)
        field.inputWindows = windows
        field.changed = { [weak self] in self?.refresh() }
        field.review = { [weak self] signature in
            guard let self else { return }
            shortcut.stringValue = signature
            if fault == .ignoredReview { return }
            reviewDraft()
            if fault == .doubleReview { reviewDraft() }
        }
        field.declined = { [weak self] in
            self?.responderCalls += 1
            self?.refreshRoute()
        }
        field.delegate = self
        root.addSubview(field)
        let save = CountedButton(title: "Save draft", target: self, action: #selector(saveDraft))
        save.counter = pointer
        save.setAccessibilityLabel("Save draft")
        save.frame = NSRect(x: 24, y: 272, width: 180, height: 36)
        root.addSubview(save)
        if fault == .draftHealthy {
            let receiver = KeyReceiver(frame: NSRect(x: 224, y: 272, width: 292, height: 36))
            receiver.inputWindows = windows
            receiver.setAccessibilityElement(true)
            receiver.setAccessibilityRole(.textArea)
            receiver.setAccessibilityLabel("Key sample")
            receiver.setAccessibilityEnabled(true)
            receiver.trace.setAccessibilityIdentifier("keySample")
            receiver.trace.frame = NSRect(x: 24, y: 444, width: 492, height: 24)
            root.addSubview(receiver)
            root.addSubview(receiver.trace)
        }
        for (field, identifier, y) in [
            (shortcut, "shortcut", 238), (review, "review", 208), (route, "menuRoute", 178),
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

    private func reviewDraft() {
        reviews += 1
        let value = fault == .reviewedOldDraft ? initial : field.string
        review.stringValue = "Reviewed \(reviews) \(value)"
    }

    @objc func menuReview(_ sender: NSMenuItem) {
        menuCalls += 1
        refreshRoute()
    }

    private func refreshRoute() {
        route.stringValue = "\(responderCalls) responder, \(menuCalls) menu"
    }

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

private final class DraftView: NSTextView {
    var inputWindows: InputWindows?
    var fault: Fault?
    var changed: (() -> Void)?
    var review: ((String) -> Void)?
    var declined: (() -> Void)?
    private(set) var events: [String] = []
    private var swallowed = false

    override func keyDown(with event: NSEvent) {
        inputWindows?.record(event, at: self)
        defer { changed?() }
        events.append("D" + keySignature(event))
        if fault == .shortSelection, !swallowed, event.keyCode == 123, event.modifierFlags.contains(.shift) {
            swallowed = true
            return
        }
        if fault == .ignoredForwardDelete && event.keyCode == 117 { return }
        if fault == .lostWordSelection && event.modifierFlags.contains([.shift, .option]) { return }
        super.keyDown(with: event)
    }

    override func keyUp(with event: NSEvent) {
        inputWindows?.record(event, at: self)
        events.append("U" + keySignature(event))
        super.keyUp(with: event)
        changed?()
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.keyCode == 36 {
            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            if flags == .command {
                inputWindows?.record(event, at: self)
                review?(keySignature(event))
                return true
            }
            if flags == [.command, .shift] {
                // A deliberate bug. The responder changed state but claims it
                // did nothing. AppKit may still offer the command to a menu.
                inputWindows?.record(event, at: self)
                declined?()
                return false
            }
        }
        return super.performKeyEquivalent(with: event)
    }
}

private final class KeyReceiver: NSView {
    var inputWindows: InputWindows?
    override var acceptsFirstResponder: Bool { true }
    let trace = NSTextField(labelWithString: "Waiting for a key")
    private var count = 0

    override func draw(_ dirtyRect: NSRect) {
        NSColor.textBackgroundColor.setFill()
        bounds.fill()
        NSAttributedString(
            string: "Key sample", attributes: [.foregroundColor: NSColor.textColor]
        ).draw(at: NSPoint(x: 12, y: 10))
    }

    override func mouseDown(with event: NSEvent) {
        _ = window?.makeFirstResponder(self)
    }

    override func mouseUp(with event: NSEvent) {}

    override func keyDown(with event: NSEvent) {
        inputWindows?.record(event, at: self)
        count += 1
        trace.stringValue = "\(count) D" + keySignature(event)
    }

    override func keyUp(with event: NSEvent) {
        inputWindows?.record(event, at: self)
        trace.stringValue += " U" + keySignature(event)
    }
}
