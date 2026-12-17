import AppKit

/// An ordinary AppKit component. Only its test target depends on AppKitTesting.
@MainActor
public final class TagEditor: NSViewController {
    private let field = NSTextField(string: "")
    private let feedback = NSTextField(labelWithString: "No tags yet")

    /// Tests can observe requests before the key-window and system delivery checks.
    public var announce: @MainActor (NSWindow, String) -> Void = { window, message in
        window.announceFeedback(message)
    }

    public override func loadView() {
        let content = NSView(frame: NSRect(x: 0, y: 0, width: 400, height: 160))
        field.setAccessibilityLabel("Tag")
        field.frame = NSRect(x: 24, y: 96, width: 210, height: 24)
        content.addSubview(field)

        let add = NSButton(title: "Add tag", target: self, action: #selector(addTag))
        add.keyEquivalent = "\r"
        add.frame = NSRect(x: 248, y: 92, width: 116, height: 32)
        content.addSubview(add)
        feedback.frame = NSRect(x: 24, y: 42, width: 340, height: 28)
        content.addSubview(feedback)
        view = content
    }

    @objc private func addTag() {
        let tag = field.stringValue.trimmingCharacters(in: .whitespaces)
        if tag.isEmpty {
            feedback.stringValue = "Enter a tag"
            view.window?.makeFirstResponder(field)
        } else {
            feedback.stringValue = "Added \(tag)"
            field.stringValue = ""
        }
        if let window = view.window { announce(window, feedback.stringValue) }
    }
}

extension NSWindow {
    @MainActor
    func announceFeedback(_ text: String) {
        guard isVisible, isKeyWindow else { return }
        NSAccessibility.post(
            element: self, notification: .announcementRequested,
            userInfo: [
                .announcement: text,
                .priority: NSAccessibilityPriorityLevel.medium.rawValue,
            ])
    }
}
