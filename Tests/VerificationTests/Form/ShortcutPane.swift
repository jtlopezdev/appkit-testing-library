import AppKit

/// A real text field stays in front of six native button bindings. Capturing
/// what AppKit accepted separately from the action exposes a swallowed shortcut.
@MainActor
final class ShortcutPane: NSViewController {
    static let size = NSSize(width: 560, height: 422)

    private let fault: Fault
    private let field = NSTextField(string: "")
    private let review = NSTextField(labelWithString: "No review")
    private let saved = NSTextField(labelWithString: "Not saved")
    private let copied = NSTextField(labelWithString: "No copy")
    private let dismissal = NSTextField(labelWithString: "Open")
    private let flagged = NSTextField(labelWithString: "Not flagged")
    private let pointer = NSTextField(labelWithString: "0")
    private let route = NSTextField(labelWithString: "0 link, 0 intercepted")
    private var reviews = 0
    private var saves = 0
    private var copies = 0
    private var dismissals = 0
    private var flags = 0
    private var links = 0
    private var interceptions = 0

    init(fault: Fault) {
        self.fault = fault
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { nil }

    override func loadView() {
        let root = ShortcutContainer(frame: NSRect(origin: .zero, size: Self.size))
        root.intercepted = { [weak self] in
            self?.interceptions += 1
            self?.updateRoute()
        }
        field.setAccessibilityLabel("Draft title")
        field.frame = NSRect(x: 24, y: 366, width: 512, height: 28)
        root.addSubview(field)

        func button(
            _ name: String, _ selector: Selector, _ key: String, _ flags: NSEvent.ModifierFlags,
            _ effect: NSTextField, _ id: String, _ y: Int
        ) -> ShortcutControl {
            let button = ShortcutControl(title: name, target: self, action: selector)
            button.setAccessibilityLabel(name)
            button.keyEquivalent = key
            button.keyEquivalentModifierMask = flags
            button.frame = NSRect(x: 20, y: y, width: 150, height: 36)
            root.addSubview(button)
            effect.setAccessibilityIdentifier(id)
            effect.frame = NSRect(x: 182, y: y + 4, width: 170, height: 24)
            root.addSubview(effect)
            let event = NSTextField(labelWithString: "None")
            event.setAccessibilityIdentifier(id + "Event")
            event.frame = NSRect(x: 360, y: y + 4, width: 180, height: 24)
            root.addSubview(event)
            button.accepted = event
            return button
        }
        _ = button(
            "Review", #selector(reviewTitle), fault == .missingReviewKey ? "" : "\r",
            [], review, "review", 300)
        let save = button(
            "Save", #selector(saveTitle), fault == .missingSaveKey ? "" : "s",
            .command, saved, "save", 248)
        save.pointer = pointer
        _ = button(
            "Save a copy", #selector(copyTitle), fault == .missingCopyKey ? "" : "S",
            [.command, .shift], copied, "copy", 196)
        _ = button("Dismiss", #selector(dismissPreview), "\u{1B}", [], dismissal, "dismiss", 144)
        _ = button("Link", #selector(link), "k", .command, route, "linkRoute", 92)
        _ = button("Flag", #selector(flag), "!", [.command, .shift], flagged, "flag", 40)
        pointer.setAccessibilityIdentifier("pointer")
        pointer.frame = NSRect(x: 24, y: 6, width: 180, height: 24)
        root.addSubview(pointer)
        view = root
    }

    @objc private func reviewTitle() {
        reviews += 1
        review.stringValue = "Reviewed \(reviews) \(field.stringValue)"
    }

    @objc private func saveTitle() {
        saves += 1
        let value = fault == .staleShortcutTitle ? "old" : field.stringValue
        saved.stringValue = "Saved \(saves) \(value)"
    }

    @objc private func copyTitle() {
        makeCopy()
        if fault == .duplicateShortcutCopy { makeCopy() }
    }

    private func makeCopy() {
        copies += 1
        copied.stringValue = "Copied \(copies) \(field.stringValue)"
    }

    @objc private func dismissPreview() {
        if fault == .ignoredDismissal { return }
        dismissals += 1
        dismissal.stringValue = "Dismissed \(dismissals)"
    }

    @objc private func link() {
        links += 1
        updateRoute()
    }

    @objc private func flag() {
        flags += 1
        flagged.stringValue = "Flagged \(flags) \(field.stringValue)"
    }

    private func updateRoute() {
        route.stringValue = "\(links) link, \(interceptions) intercepted"
    }
}

private final class ShortcutContainer: NSView {
    var intercepted: (() -> Void)?

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command,
            event.charactersIgnoringModifiers == "k"
        {
            intercepted?()
            return true
        }
        return super.performKeyEquivalent(with: event)
    }
}

private final class ShortcutControl: NSButton {
    weak var pointer: NSTextField?
    weak var accepted: NSTextField?

    override func mouseDown(with event: NSEvent) {
        pointer?.integerValue += 1
        super.mouseDown(with: event)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let handled = super.performKeyEquivalent(with: event)
        if handled, let accepted {
            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask).rawValue >> 16
            let text = event.characters?.utf16.map(String.init).joined(separator: "+") ?? "-"
            let ignoring =
                event.charactersIgnoringModifiers?.utf16.map(String.init).joined(separator: "+") ?? "-"
            let signature = "\(event.keyCode)/\(flags)/\(text)/\(ignoring)"
            let prior = accepted.stringValue
            accepted.stringValue = prior == "None" ? signature : prior + " " + signature
        }
        return handled
    }
}
