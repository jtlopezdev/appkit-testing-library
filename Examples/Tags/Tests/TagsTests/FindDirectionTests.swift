import AppKit
import AppKitTesting
import Testing

@Test @MainActor
func findButtonsWrapInOppositeDirections() throws {
    let reader = TagReader()
    reader.string = "🐇 cat Cat cat cat"
    reader.isEditable = false
    reader.setAccessibilityLabel("Tag list")
    let next = NSButton(title: "Next", target: reader, action: #selector(TagReader.nextMatch))
    let previous = NSButton(title: "Previous", target: reader, action: #selector(TagReader.previousMatch))
    let root = NSView()
    for view in [reader, next, previous] { root.addSubview(view) }
    let host = try AppKitHost(root)
    defer { host.close() }
    reader.frame = NSRect(x: 10, y: 60, width: 300, height: 100)
    next.frame = NSRect(x: 10, y: 10, width: 100, height: 32)
    previous.frame = NSRect(x: 120, y: 10, width: 100, height: 32)
    reader.setSelectedRange(NSRange(location: 15, length: 3))

    let document = try host.textArea("Tag list")
    let original = try document.textSelection
    try #require(original.range == NSRange(location: 15, length: 3) && original.text == "cat")
    try host.button("Next").press()
    let afterNext = try document.textSelection
    #expect(afterNext.range == NSRange(location: 3, length: 3))
    #expect(afterNext.text == original.text && afterNext != original)
    try host.button("Previous").press()
    let afterPrevious = try document.textSelection
    #expect(afterPrevious == original)
    #expect(reader.searches == 2)
    try host.checkIsolation()
}

private final class TagReader: NSTextView {
    private(set) var searches = 0

    @objc func nextMatch() { findTag(backwards: false) }
    @objc func previousMatch() { findTag(backwards: true) }

    private func findTag(backwards: Bool) {
        searches += 1
        let matches = string.ranges(of: "cat").map { NSRange($0, in: string) }
        guard let current = matches.firstIndex(of: selectedRange()) else { return }
        let step = backwards ? -1 : 1
        setSelectedRange(matches[(current + step + matches.count) % matches.count])
    }
}
