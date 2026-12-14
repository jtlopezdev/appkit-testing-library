import AppKit

/// Show what a button actually read from a Cocoa binding at the time of the action.
@MainActor
final class BoundTagForm: NSViewController {
    private let continuous: Bool
    private let draft = BoundDraft()
    private let result = NSTextField(labelWithString: "No review")
    private var actions = 0

    init(continuous: Bool) {
        self.continuous = continuous
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { nil }

    override func loadView() {
        let root = NSView(frame: NSRect(x: 0, y: 0, width: 420, height: 200))
        let review = NSButton(title: "Review", target: self, action: #selector(reviewTag))
        review.keyEquivalent = "\r"
        review.frame = NSRect(x: 254, y: 144, width: 142, height: 34)
        root.addSubview(review)

        let tag = NSTextField(string: "")
        tag.setAccessibilityLabel("Tag")
        tag.isAutomaticTextCompletionEnabled = false
        tag.frame = NSRect(x: 24, y: 104, width: 372, height: 28)
        tag.bind(
            .value, to: draft, withKeyPath: #keyPath(BoundDraft.name),
            options: [.continuouslyUpdatesValue: continuous])
        root.addSubview(tag)
        let notes = NSTextField(string: "")
        notes.setAccessibilityLabel("Notes")
        notes.frame = NSRect(x: 24, y: 64, width: 372, height: 28)
        root.addSubview(notes)
        tag.nextKeyView = notes
        notes.nextKeyView = tag

        let preview = NSTextField(labelWithString: "")
        preview.setAccessibilityIdentifier("boundName")
        preview.bind(.value, to: draft, withKeyPath: #keyPath(BoundDraft.name))
        preview.frame = NSRect(x: 24, y: 148, width: 208, height: 24)
        root.addSubview(preview)
        result.setAccessibilityIdentifier("review")
        result.frame = NSRect(x: 24, y: 18, width: 372, height: 24)
        root.addSubview(result)
        view = root
    }

    @objc private func reviewTag() {
        actions += 1
        result.stringValue = "Review \(actions) [\(draft.name)]"
    }
}

@MainActor
private final class BoundDraft: NSObject {
    @objc dynamic var name = ""
}
