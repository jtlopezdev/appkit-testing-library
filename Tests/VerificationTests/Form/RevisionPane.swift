import AppKit

/// A prefilled note, its search results and the published copy are distinct
/// observations. Only the app's own editor supplies the live range readout.
@MainActor
final class RevisionPane: NSViewController, NSTextViewDelegate, NSSearchFieldDelegate {
    static let size = NSSize(width: 540, height: 572)
    private static let initialTitle = "🧑‍💻冬B"
    private static let initialText = "one two\n🌙 abc\nthree"

    private let heading = NSTextField(string: initialTitle)
    private let commands = HeadingCommands()
    private let find = NSSearchField(string: initialTitle)
    private let style = NSComboBox()
    private let body = RevisionView()
    private let position = NSTextField(labelWithString: "No selection")
    private let matches = NSTextField(labelWithString: "No search")
    private let receipt = NSTextField(labelWithString: "Unpublished")
    private let edits = NSTextField(labelWithString: "0")
    private let pointer = NSTextField(labelWithString: "0")
    private let popups = NSTextField(labelWithString: "Menus 0, lists 0")
    private let fault: Fault
    private var published = 0
    private var menus = 0
    private var lists = 0

    init(fault: Fault) {
        self.fault = fault
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { nil }

    override func loadView() {
        let root = NSView(frame: NSRect(origin: .zero, size: Self.size))
        for (field, label, y) in [(heading, "Heading", 524), (find, "Find", 484), (style, "Style", 444)] {
            let title = NSTextField(labelWithString: label)
            title.frame = NSRect(x: 24, y: y, width: 100, height: 26)
            root.addSubview(title)
            field.setAccessibilityLabel(label)
            field.frame = NSRect(x: 126, y: y, width: 384, height: 28)
            root.addSubview(field)
        }
        style.addItems(withObjectValues: ["Plain", "Quote", "Code"])
        style.stringValue = "Plain"
        find.delegate = self
        // This case tests editor navigation. A completion window can take
        // the vertical arrows even while the heading keeps keyboard focus.
        heading.isAutomaticTextCompletionEnabled = false
        let readiness = HeadingReadiness(labelWithString: "Heading status")
        readiness.heading = heading
        readiness.setAccessibilityIdentifier("headingReady")
        readiness.font = .systemFont(ofSize: 10)
        readiness.frame = NSRect(x: 376, y: 302, width: 120, height: 12)
        root.addSubview(readiness)
        heading.delegate = commands
        commands.trace.setAccessibilityIdentifier("headingCommands")
        commands.trace.frame = NSRect(x: 24, y: 246, width: 492, height: 20)
        root.addSubview(commands.trace)
        heading.nextKeyView = find
        find.nextKeyView = style
        style.nextKeyView = body
        body.frame = NSRect(x: 24, y: 316, width: 486, height: 112)
        body.setAccessibilityLabel("Note")
        body.fault = fault
        body.isRichText = false
        body.isAutomaticSpellingCorrectionEnabled = false
        body.isAutomaticTextReplacementEnabled = false
        body.font = .systemFont(ofSize: 16)
        body.string = Self.initialText
        body.delegate = self
        root.addSubview(body)
        let publish = CountedButton(title: "Publish", target: self, action: #selector(publishNote))
        publish.counter = pointer
        publish.setAccessibilityLabel("Publish")
        publish.frame = NSRect(x: 20, y: 264, width: 160, height: 36)
        root.addSubview(publish)
        body.intercepts.setAccessibilityIdentifier("intercepts")
        body.intercepts.frame = NSRect(x: 190, y: 270, width: 78, height: 24)
        root.addSubview(body.intercepts)
        popups.setAccessibilityIdentifier("popups")
        popups.frame = NSRect(x: 288, y: 270, width: 224, height: 24)
        root.addSubview(popups)
        for (label, identifier, y) in [
            (position, "position", 230), (matches, "matches", 200), (receipt, "published", 170),
            (edits, "edits", 140), (pointer, "pointer", 110), (body.trace, "trace", 80),
            (body.otherOffers, "otherOffers", 50), (body.focusedOffers, "focusedOffers", 20),
        ] {
            label.setAccessibilityIdentifier(identifier)
            label.frame = NSRect(x: 24, y: y, width: 492, height: 24)
            root.addSubview(label)
        }
        view = root
        let center = NotificationCenter.default
        center.addObserver(
            self, selector: #selector(selectionChanged), name: NSTextView.didChangeSelectionNotification,
            object: nil)
        center.addObserver(
            self, selector: #selector(openedList), name: NSComboBox.willPopUpNotification, object: style)
        center.addObserver(
            self, selector: #selector(openedMenu), name: NSMenu.didBeginTrackingNotification, object: nil)
    }

    @objc private func selectionChanged(_ note: Notification) {
        guard let editor = note.object as? NSTextView,
            editor === body || editor === heading.currentEditor() || editor === find.currentEditor()
        else { return }
        let range = editor.selectedRange()
        position.stringValue = "\(range.location)+\(range.length)"
    }

    func textView(
        _ textView: NSTextView, shouldChangeTextIn affectedCharRange: NSRange, replacementString: String?
    ) -> Bool {
        fault != .vetoedInitial || replacementString != "H"
    }

    func controlTextDidChange(_ notification: Notification) { updateMatches() }

    func textDidChange(_ notification: Notification) {
        edits.integerValue += 1
        if fault != .staleMatchCount { updateMatches() }
    }

    private func updateMatches() {
        let query = find.currentEditor()?.string ?? find.stringValue
        let count = body.string.components(separatedBy: query).count - 1
        matches.stringValue = "\(count) found"
    }

    @objc private func publishNote() {
        published += 1
        let title = fault == .publishedOldHeading ? Self.initialTitle : heading.stringValue
        let text = fault == .publishedOldBody ? Self.initialText : body.string
        receipt.stringValue = "Published \(published) \(title) | \(text)"
        body.interceptNavigation = true
        // The separate popup checks run only after the last paired edit.
        let menu = NSMenu()
        menu.addItem(withTitle: "Previous term", action: nil, keyEquivalent: "")
        find.searchMenuTemplate = menu
    }

    @objc private func openedMenu(_ note: Notification) {
        guard let menu = note.object as? NSMenu, menu.item(withTitle: "Previous term") != nil else { return }
        menus += 1
        popups.stringValue = "Menus \(menus), lists \(lists)"
    }

    @objc private func openedList(_ note: Notification) {
        lists += 1
        popups.stringValue = "Menus \(menus), lists \(lists)"
    }
}

// Preserve native text interpretation. Record commands offered to the field
// editor's client even when a subsequent key restores the original selection.
@MainActor
private final class HeadingCommands: NSObject, NSTextFieldDelegate {
    let trace = NSTextField(labelWithString: "None")
    private var names: [String] = []

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        names.append(NSStringFromSelector(selector))
        trace.stringValue = names.joined(separator: " ")
        return false
    }
}

private final class RevisionView: NSTextView {
    var fault: Fault?
    let trace = NSTextField(labelWithString: "")
    let otherOffers = NSTextField(labelWithString: "None")
    let focusedOffers = NSTextField(labelWithString: "None")
    let intercepts = NSTextField(labelWithString: "0")
    var interceptNavigation = false
    private var phases: [String] = []

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.modifierFlags.contains(.command), (123...126).contains(event.keyCode) {
            let focused = window?.firstResponder === self
            let offers = focused ? focusedOffers : otherOffers
            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask).rawValue >> 16
            let key = "\(event.keyCode)/\(flags)"
            offers.stringValue = offers.stringValue == "None" ? key : offers.stringValue + " " + key
            // Deliberately swallow a key intended for a different field.
            if interceptNavigation, !focused, event.keyCode == 123 {
                intercepts.integerValue += 1
                return true
            }
        }
        return super.performKeyEquivalent(with: event)
    }

    override func keyDown(with event: NSEvent) {
        record("D", event)
        if fault == .missedLineStart, event.keyCode == 123, event.modifierFlags.contains(.command),
            !event.modifierFlags.contains(.shift)
        {
            return
        }
        if fault == .partialRevision, event.keyCode == 126, event.modifierFlags.contains([.command, .shift]) {
            return
        }
        super.keyDown(with: event)
    }

    override func keyUp(with event: NSEvent) {
        record("U", event)
        super.keyUp(with: event)
    }

    private func record(_ phase: String, _ event: NSEvent) {
        phases.append(phase + keySignature(event))
        trace.stringValue = phases.joined(separator: " ")
    }
}

// A shortcut offer can reach the key window even while another window takes
// its vertical arrows. Expose the current route without posting any input.
@MainActor
private final class HeadingReadiness: NSTextField {
    weak var heading: NSTextField?

    override func accessibilityValue() -> String? {
        guard let window, let heading,
            let editor = heading.currentEditor(), window.firstResponder === editor
        else { return "No heading editor" }
        guard window.isKeyWindow else { return "Inactive window" }
        if NSApp.windows.contains(where: { $0 !== window && $0.isVisible }) {
            return "Additional window"
        }
        return "Ready"
    }
}
