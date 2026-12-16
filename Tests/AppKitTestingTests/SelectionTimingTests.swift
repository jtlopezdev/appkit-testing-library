import AppKit
import AppKitTesting
import Testing

@MainActor
struct SelectionTimingTests {
    @Test func measureSelectionsAcrossFormSizes() async throws {
        let extended = ProcessInfo.processInfo.environment["APPKIT_TESTING_MEASURE"] == "1"
        for count in (extended ? [40, 160, 640] : [40]) {
            let panel = NSView()
            for index in 0..<count {
                let label = NSTextField(labelWithString: "Field \(index)")
                label.frame = NSRect(
                    x: 8 + 128 * (index % 8), y: 52 + 20 * (index / 8), width: 120, height: 18)
                panel.addSubview(label)
            }
            let field = NSTextField(string: "A🌙🌙A")
            field.alignment = .center
            field.font = .monospacedSystemFont(ofSize: 16, weight: .regular)
            field.frame = NSRect(x: 12, y: 10, width: 332, height: 28)
            panel.addSubview(field)
            let host = try AppKitHost(panel, size: NSSize(width: 1040, height: 60 + 20 * (count / 8)))
            defer { host.close() }
            try #require(try host.byRole(.staticText).oneOrMore().count == count)
            let item = try host.byRole(.textField).exactlyOne()
            try item.focusForEditing()
            let editor = try #require(field.currentEditor() as? NSTextView)
            var times: [String: [Double]] = [:]
            let full = NSRange(location: 0, length: 6)
            let caret = NSRange(location: 3, length: 0)
            let operations: [(String, NSRange, () throws -> Void)] = [
                ("center caret", caret, { try item.placeCaretAtCenter() }),
                ("stable center caret", caret, { try item.placeCaretAtCenter(requiringStableIndex: true) }),
                ("Select All", full, { try item.selectAllText() }),
            ]
            for round in 0...(extended ? 21 : 2) {
                for position in operations.indices {
                    let (operation, expected, perform) = operations[(position + round) % operations.count]
                    let initial = expected == full ? caret : full
                    editor.setSelectedRange(initial)
                    try #require(editor.selectedRange() == initial)
                    let start = ContinuousClock.now
                    try perform()
                    let duration = start.duration(to: .now).components
                    if round > 0 {
                        let ms = Double(duration.seconds) * 1000 + Double(duration.attoseconds) / 1e15
                        times[operation, default: []].append(ms)
                    }
                    try #require(try item.textSelection().range == expected)
                    try #require(editor.selectedRange() == expected && editor.string == "A🌙🌙A")
                    try #require(field.currentEditor() === editor && panel.window?.firstResponder === editor)
                    try host.checkIsolation()
                    await Task.yield()
                }
            }
            if extended {
                for key in times.keys.sorted() {
                    let sorted = try #require(times[key]?.sorted())
                    try #require(sorted.count == 21)
                    let median = String(format: "%.3f", sorted[10])
                    let p95 = String(format: "%.3f", sorted[19])
                    print(
                        "MEASURE  \(count) labels, 21 warm \(key) calls, median \(median) ms, p95 \(p95) ms")
                }
            }
        }
    }
}
