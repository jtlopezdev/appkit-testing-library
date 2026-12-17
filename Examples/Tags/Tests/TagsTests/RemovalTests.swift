import AppKit
import AppKitTesting
import Testing

@Test @MainActor
func removingOneTagKeepsTheOther() async throws {
    let list = RemovableTags(["Swift", "AppKit"])
    let host = try AppKitHost(list)
    defer { host.close() }

    let swift = host.byRole(.group, name: "Swift")
    try await swift.waitForRemoval { row in
        try host.byRole(.button, name: "Remove", within: row).exactlyOne().press()
    }
    _ = try host.byRole(.group, name: "AppKit").exactlyOne()
    #expect(list.tags == ["AppKit"])
}

private final class RemovableTags: NSStackView {
    private(set) var tags: [String]

    init(_ tags: [String]) {
        self.tags = tags
        super.init(frame: .zero)
        orientation = .vertical
        for tag in tags {
            let remove = NSButton(title: "Remove", target: self, action: #selector(removeTag))
            let row = NSStackView(views: [NSTextField(labelWithString: tag), remove])
            row.setAccessibilityElement(true)
            row.setAccessibilityRole(.group)
            row.setAccessibilityLabel(tag)
            addArrangedSubview(row)
        }
    }

    required init?(coder: NSCoder) { nil }

    @objc private func removeTag(_ sender: NSButton) {
        guard let row = sender.superview, let index = arrangedSubviews.firstIndex(of: row) else { return }
        tags.remove(at: index)
        row.removeFromSuperview()
    }
}
