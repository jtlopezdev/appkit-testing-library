import AppKit
import AppKitTesting
import Testing

@MainActor
struct QuerySequenceTests {
    /// Every subset of the same controls, then the same subsets in reverse
    /// accessibility order. The fixture determines the expected matches.
    @Test func scopedLookupsKeepTheirCardinalityAsRowsChange() async throws {
        let group = NSView()
        group.setAccessibilityElement(true)
        group.setAccessibilityRole(.group)
        group.setAccessibilityLabel("Records")
        let outside = NSButton(title: "Edit", target: nil, action: nil)
        let host = try AppKitHost(NSStackView(views: [group, outside]))
        defer { host.close() }
        let extended = ProcessInfo.processInfo.environment["APPKIT_TESTING_STRESS"] == "1"
        let count = extended ? 8 : 3
        let cells = try (0..<count).map { index in
            let button = NSButton(title: "Edit", target: nil, action: nil)
            button.setAccessibilityIdentifier("row-\(index)")
            group.addSubview(button)
            return try #require(button.cell)
        }
        let scope = try host.byRole(.group, name: "Records").exactlyOne()
        let edits = host.byRole(.button, name: "Edit", within: scope)
        var samples = 0
        for reversed in [false, true] {
            for mask in 0..<(1 << count) {
                var indices = cells.indices.filter { mask & (1 << $0) != 0 }
                if reversed { indices.reverse() }
                group.setAccessibilityChildren(indices.map { cells[$0] })
                let expected = indices.map { "row-\($0)" }
                let located = try edits.all()
                #expect(located.map(\.atLookup.identifier) == expected)
                let counted = try await edits.waitForCount(expected.count, timeout: .zero)
                #expect(counted.map(\.atLookup.identifier) == expected)
                if expected.isEmpty {
                    expectFailure(.missing) { _ = try edits.oneOrMore() }
                } else {
                    let required = try edits.oneOrMore()
                    #expect(required.map(\.atLookup.identifier) == expected)
                }
                switch expected.count {
                case 0:
                    expectFailure(.missing) { _ = try edits.exactlyOne() }
                    #expect(try edits.atMostOne() == nil)
                case 1:
                    let match = try edits.exactlyOne()
                    let optional = try edits.atMostOne()
                    #expect(match.atLookup.identifier == expected.first)
                    #expect(optional?.atLookup.identifier == expected.first)
                default:
                    expectFailure(.ambiguous) { _ = try edits.exactlyOne() }
                    expectFailure(.ambiguous) { _ = try edits.atMostOne() }
                }
                samples += 1
            }
        }
        try host.checkIsolation()
        #expect(samples == (extended ? 512 : 16))
        print("MEASURE  \(samples) scoped query combinations across both accessibility orders")
    }

    /// Two successful waits can describe different instances of a control.
    @Test func replacingAFieldBetweenWaitsCannotCombineTwoPartialMatches() async throws {
        let first = NSTextField(string: "")
        first.setAccessibilityLabel("Tag")
        let root = NSView()
        root.addSubview(first)
        let host = try AppKitHost(root)
        defer { host.close() }
        let tag = host.byRole(.textField, name: "Tag")
        let original = try tag.exactlyOne()
        try original.focusForEditing()
        try host.typePrintableASCII("draft")
        let focused = try await tag.wait(for: .focused, timeout: .zero)
        #expect(!original.atLookup.isFocused)
        #expect(try original.hasFocusNow())
        #expect(focused.atLookup.value == "draft")

        first.removeFromSuperview()
        let replacement = NSTextField(string: "saved")
        replacement.setAccessibilityLabel("Tag")
        root.addSubview(replacement)
        let saved = try await tag.wait(for: .value("saved"), timeout: .zero)
        #expect(!saved.atLookup.isFocused)
        #expect(focused.atLookup.isFocused)
        #expect(focused.atLookup.value == "draft")
        expectFailure(.stale) { try focused.focusForEditing() }
        let failure = await #expect(throws: AppKitTestError.self) {
            try await tag.waitUntil(timeout: .zero) { $0.isFocused && $0.value == "saved" }
        }
        #expect(failure?.reason == .timedOut)
        #expect(replacement.currentEditor() == nil)
        try host.checkIsolation()
    }

    /// A single lookup can cross a native state transition. Even a wait
    /// that returns the matching handle cannot authorize a later action.
    @Test func aMatchingValueCannotAuthorizeFocusAfterTheFieldDisablesItself() async throws {
        let input = DisablingField(string: "draft")
        input.setAccessibilityLabel("Tag")
        let host = try AppKitHost(input)
        defer { host.close() }
        let tag = host.byRole(.textField, name: "Tag")
        let before = try tag.exactlyOne()
        try #require(before.atLookup.isEnabled)
        input.disableOnRead = true
        let saved = try await tag.waitUntil(timeout: .zero) { $0.value == "saved" }
        #expect(saved.atLookup.value == "saved")
        #expect(!input.isEnabled)
        expectFailure(.disabled) { try saved.focusForEditing() }
        let after = try tag.exactlyOne()
        #expect(!after.atLookup.isEnabled)
        #expect(!after.atLookup.isFocused)
        #expect(input.currentEditor() == nil)
        try host.checkIsolation()
    }
}

private final class DisablingField: NSTextField {
    var disableOnRead = false

    override func accessibilityValue() -> String? {
        if disableOnRead {
            disableOnRead = false
            isEnabled = false
            stringValue = "saved"
        }
        return stringValue
    }
}
