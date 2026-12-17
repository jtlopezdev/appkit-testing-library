import AppKit
import AppKitTesting
import Testing

@MainActor
struct InterleavedEditorTests {
    /// Keep every editor active. Change windows between individual keys,
    /// including when focus switches between clients of a shared editor.
    @Test func concurrentFixturesKeepTheirOwnFieldEditorsAndActions() async throws {
        let extended = ProcessInfo.processInfo.environment["APPKIT_TESTING_STRESS"] == "1"
        let count = extended ? 16 : 4
        let rounds = extended ? 8 : 2
        let fixtures = try (0..<count).map { _ in try Fixture() }
        defer { for fixture in fixtures { fixture.host.close() } }
        try #require(Set(fixtures.map { ObjectIdentifier($0.editor) }).count == count)
        var commits = 0
        var characters = 0
        for round in 0..<rounds {
            for field in [0, 1] {
                let values = fixtures.indices.map { index in
                    String(format: "%02d%02d%d", index, round, field)
                }
                for length in 1...5 {
                    for step in fixtures.indices {
                        let index = (step + length + round) % count
                        let fixture = fixtures[index]
                        let prefix = String(values[index].prefix(length))
                        try fixture.host.typePrintableASCII(String(prefix.suffix(1)))
                        await Task.yield()
                        try fixture.verify(field, value: prefix, commits: round * 2 + field)
                        characters += 1
                    }
                }
                for index in fixtures.indices.reversed() {
                    let fixture = fixtures[index]
                    let prior = round * 2 + field
                    try fixture.host.pressKey(.tab, modifiers: field == 0 ? [] : .shift)
                    await Task.yield()
                    try #require(fixture.form.receipts.count == prior + 1)
                    try #require(fixture.form.receipts.last == "\(field)/\(values[index])")
                    try #require(fixture.form.fields[field].stringValue == values[index])
                    try #require(fixture.form.fields[1 - field].currentEditor() === fixture.editor)
                    try fixture.host.checkIsolation()
                    commits += 1
                }
            }
        }
        #expect(characters == (extended ? 1280 : 80))
        #expect(commits == (extended ? 256 : 16))

        // Close each fixture with a pending edit. The next fixture still
        // owns the same editor, the same selection and its own draft.
        for index in fixtures.indices { try fixtures[index].host.typePrintableASCII("pending\(index)") }
        for index in fixtures.indices {
            let fixture = fixtures[index]
            try fixture.verify(0, value: "pending\(index)", commits: 2 * rounds)
            fixture.host.close()
            await Task.yield()
            #expect(fixture.form.window == nil)
            #expect(fixture.form.receipts.count == 2 * rounds)
        }
        print(
            "MEASURE  \(count) simultaneous hidden editors, \(characters) interleaved characters, \(commits) commits"
        )
    }
}

@MainActor
private struct Fixture {
    let form: Form
    let host: AppKitHost
    let editor: NSText

    init() throws {
        let root = Form()
        root.install()
        form = root
        let mounted = try AppKitHost(root)
        host = mounted
        try mounted.byRole(.textField, name: "Title").exactlyOne().focus()
        editor = try #require(root.fields[0].currentEditor())
        try mounted.checkIsolation()
    }

    func verify(_ index: Int, value: String, commits: Int) throws {
        let item = try host.byRole(.textField, name: index == 0 ? "Title" : "Notes").exactlyOne()
        let caret = NSRange(location: value.utf16.count, length: 0)
        try #require(item.atLookup.isFocused && item.atLookup.value == value)
        try #require(try item.textSelection.range == caret)
        try #require(form.fields[index].currentEditor() === editor)
        try #require(form.window?.firstResponder === editor && editor.string == value)
        try #require(form.receipts.count == commits)
        try host.checkIsolation()
    }
}

private final class Form: NSView {
    let fields = [NSTextField(), NSTextField()]
    var receipts: [String] = []

    func install() {
        for (index, field) in fields.enumerated() {
            field.frame = NSRect(x: 30, y: index == 0 ? 70 : 20, width: 220, height: 24)
            field.setAccessibilityLabel(index == 0 ? "Title" : "Notes")
            field.tag = index
            field.cell?.sendsActionOnEndEditing = true
            field.target = self
            field.action = #selector(commit)
            addSubview(field)
        }
        fields[0].nextKeyView = fields[1]
        fields[1].nextKeyView = fields[0]
    }

    @objc private func commit(_ sender: NSTextField) {
        receipts.append("\(sender.tag)/\(sender.stringValue)")
    }
}
