import AppKit
import AppKitTesting
import Testing

@Test(arguments: ["Ada", "Grace"]) @MainActor
func editingTheNamedRecordWorksInEitherOrder(_ name: String) async throws {
    for names in [["Grace", "Ada"], ["Ada", "Grace"]] {
        let rows = names.map { RecordRow(name: $0) }
        let list = NSStackView(views: rows)
        list.orientation = .vertical
        let host = try AppKitHost(list)
        defer { host.close() }
        let buttons = try host.byRole(.button, name: "Edit").oneOrMore()
        try #require(buttons.count == 2)

        try await editRecord(named: name, in: host)
        #expect(rows.map(\.edits) == names.map { $0 == name ? 1 : 0 })
        for other in names where other != name {
            _ = try recordRow(named: other, in: host).withChild(.staticText, name: "Ready").exactlyOne()
        }
        try host.checkIsolation()
    }
}

@MainActor
private func recordRow(named name: String, in host: AppKitHost) -> Locator {
    host.byRole(.group).withChild(.staticText, name: name)
}

@MainActor
private func editRecord(named name: String, in host: AppKitHost) async throws {
    let record = recordRow(named: name, in: host)
    let row = try record.exactlyOne()
    let edit = host.byRole(.button, name: "Edit", within: row)
    try await edit.wait(until: \.isEnabled).press()
    _ = try await record.withChild(.staticText, name: "Editing \(name)").wait()
}

private final class RecordRow: NSStackView {
    private let status = NSTextField(labelWithString: "Ready")
    private let name: String
    private(set) var edits = 0

    init(name: String) {
        self.name = name
        super.init(frame: .zero)
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        addArrangedSubview(NSTextField(labelWithString: name))
        addArrangedSubview(NSButton(title: "Edit", target: self, action: #selector(edit)))
        addArrangedSubview(status)
    }

    required init?(coder: NSCoder) { nil }

    @objc private func edit() {
        edits += 1
        status.stringValue = "Editing \(name)"
    }
}
