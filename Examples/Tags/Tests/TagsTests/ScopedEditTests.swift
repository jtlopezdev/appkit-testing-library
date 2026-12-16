import AppKit
import AppKitTesting
import Testing

@Test @MainActor
func editingTheNamedRecordWorksInEitherOrder() async throws {
    for names in [["Grace", "Ada"], ["Ada", "Grace"]] {
        let rows = names.map { RecordRow(name: $0) }
        let list = NSStackView(views: rows)
        list.orientation = .vertical
        let host = try AppKitHost(list)
        defer { host.close() }
        let buttons = try host.byRole(.button, name: "Edit").oneOrMore()
        try #require(buttons.count == 2)
        try await editAda(in: host)
        #expect(rows.map(\.edits) == names.map { $0 == "Ada" ? 1 : 0 })
        #expect(try host.byRole(.staticText, name: "Editing Grace").atMostOne() == nil)
        try host.checkIsolation()
    }
}

@MainActor
private func editAda(in host: AppKitHost) async throws {
    let row = try host.byRole(.group).withChild(.staticText, name: "Ada").exactlyOne()
    let edit = host.byRole(.button, name: "Edit", within: row)
    let button = try await edit.wait(for: .enabled, timeout: .seconds(2))
    try button.press()
    _ = try await host.byRole(.staticText, name: "Editing Ada").wait()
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
