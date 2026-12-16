import AppKit
import AppKitTesting
import Testing

@MainActor
struct ElementObservationTests {
    @Test func oneReadOutlivesTheHandleWithoutRetainingIt() async throws {
        weak var released: Element?
        let observed: ElementObservation
        do {
            let field = CountingField(string: "draft")
            field.setAccessibilityLabel("Tag")
            field.setAccessibilityIdentifier("tag")
            let host = try AppKitHost(field)
            defer { host.close() }
            let tag = host.byRole(.textField, name: "Tag")
            field.reads = 0
            let handle = try tag.exactlyOne()
            released = handle
            observed = handle.atLookup
            #expect(observed.role == .textField)
            #expect(observed.name == "Tag")
            #expect(observed.identifier == "tag")
            #expect(observed.isReadyForEditing)
            #expect(observed.value == "draft")
            #expect(!observed.isFocused)
            var summary = ""
            dump(observed, to: &summary)
            #expect(!summary.contains("draft"))
            #expect(field.reads == 1)
            try handle.focusForEditing()
            #expect(try handle.hasFocusNow())
            #expect(!handle.atLookup.isFocused)
            let current = try tag.read()
            #expect(current.isFocused)
            #expect(current != observed)
        }
        #expect(released == nil)
        let text = await Task.detached { observed.value }.value
        #expect(text == "draft")
    }

    @Test func aSecureReadStillWithholdsText() throws {
        let field = NSSecureTextField(string: "private")
        field.setAccessibilityLabel("Password")
        let host = try AppKitHost(field)
        defer { host.close() }
        let password = try host.byRole(.textField, name: "Password").read()
        #expect(password.value == nil)
        #expect(password.subrole == .secureTextField)
    }

    @Test func printableInputValidatesTheEntireStringBeforeSendingAnyKeys() async throws {
        let input = NSTextField(string: "")
        input.setAccessibilityLabel("Tag")
        let host = try AppKitHost(input)
        defer { host.close() }
        let tag = host.byRole(.textField, name: "Tag")
        let match = try await tag.wait(for: .readyForEditing, timeout: .zero)
        try #require(match.atLookup.isReadyForEditing)
        try match.focusForEditing()
        for suffix in ["\t", "\n", "\u{7f}", "é", "🌱"] {
            expectFailure(.unsupported) { try host.typePrintableASCII("prefix" + suffix) }
            let unchanged = try tag.read()
            #expect(unchanged.value == "")
        }
        try host.typePrintableASCII("Swift 6!")
        let typed = try tag.read()
        #expect(typed.value == "Swift 6!")
        #expect(input.currentEditor()?.string == "Swift 6!")
        try host.checkIsolation()
    }

    @Test func filteredGroupsKeepTheirRequirementsAndRejectAStaleScope() async throws {
        let panel = NSView()
        panel.setAccessibilityElement(true)
        panel.setAccessibilityRole(.group)
        panel.setAccessibilityLabel("Records")
        panel.addSubview(NSButton(title: "Edit", target: nil, action: nil))
        let host = try AppKitHost(panel)
        defer { host.close() }
        let records = host.byRole(.group, name: "Records")
        let group = try #require(records.withChild(.button, name: "Edit").oneOrMore().first)
        let absent = records.withDescendant(.button, name: "Delete")
        expectFailure(.missing) { _ = try absent.oneOrMore() }
        #expect(try absent.atMostOne() == nil)
        let edit = host.byRole(.button, name: "Edit", within: group)
        panel.isHidden = true
        let failure = await #expect(throws: AppKitTestError.self) {
            try await edit.waitUntil(timeout: .zero) { _ in
                Issue.record("A stale parent should end the wait before calling the predicate")
                return true
            }
        }
        #expect(failure?.reason == .stale)
        expectFailure(.stale) { _ = try edit.read() }
    }

    @Test func compoundWaitReturnsTheSatisfyingHandleWithoutAnotherRead() async throws {
        let root = NSView()
        let field = CountingField(string: "ready")
        field.setAccessibilityLabel("Tag")
        let host = try AppKitHost(root)
        defer { host.close() }
        let tag = host.byRole(.textField, name: "Tag")
        Task { @MainActor in
            root.addSubview(field)
            field.reads = 0
        }
        let matched = try await tag.waitUntil { $0.isReadyForEditing && $0.value == "ready" }
        #expect(field.reads == 1)
        #expect(matched.atLookup.value == "ready")
        field.removeFromSuperview()
        let replacement = NSTextField(string: "ready")
        replacement.setAccessibilityLabel("Tag")
        root.addSubview(replacement)
        expectFailure(.stale) { try matched.focusForEditing() }
        #expect(replacement.currentEditor() == nil)
        #expect(try tag.read() == matched.atLookup)
        try host.checkIsolation()
    }

    @Test func aCompoundWaitPropagatesErrorsAndChecksCancellationAndClosure() async throws {
        let button = NSButton(title: "Save", target: nil, action: nil)
        let host = try AppKitHost(button)
        defer { host.close() }
        let save = host.byRole(.button, name: "Save")
        enum Failure: Error { case stop }
        await #expect(throws: Failure.stop) {
            try await save.waitUntil { _ in throw Failure.stop }
        }
        let cancelled = Task {
            try await save.waitUntil { _ in
                withUnsafeCurrentTask { $0?.cancel() }
                return true
            }
        }
        await #expect(throws: CancellationError.self) { try await cancelled.value }
        let closed = await #expect(throws: AppKitTestError.self) {
            try await save.waitUntil { _ in
                host.close()
                return true
            }
        }
        #expect(closed?.reason == .closed)
    }

    @Test func predicateWaitRequiresOneMatchAndRedactsTimeoutValues() async throws {
        let field = NSTextField(string: "confidential")
        field.setAccessibilityLabel("Tag")
        field.isEnabled = false
        let other = NSTextField(string: "")
        other.setAccessibilityLabel("Tag")
        let root = NSView()
        root.addSubview(field)
        let host = try AppKitHost(root)
        defer { host.close() }
        let tag = host.byRole(.textField, name: "Tag")
        let input = try tag.read()
        #expect(input.isEditable == true)
        #expect(!input.isReadyForEditing)
        let timeout = await #expect(throws: AppKitTestError.self) {
            try await tag.waitUntil(timeout: .zero) { $0.value == "unpublished" }
        }
        #expect(timeout?.reason == .timedOut)
        #expect(timeout?.description.contains("disabled") == true)
        #expect(timeout?.description.contains("confidential") == false)
        #expect(timeout?.description.contains("unpublished") == false)
        root.addSubview(other)
        let ambiguous = await #expect(throws: AppKitTestError.self) {
            try await tag.waitUntil(timeout: .zero) { _ in
                Issue.record("A predicate must never choose among duplicates")
                return true
            }
        }
        #expect(ambiguous?.reason == .ambiguous)
        #expect(ambiguous?.candidates.count == 2)
    }
}

private final class CountingField: NSTextField {
    var reads = 0
    override func accessibilityValue() -> String? {
        reads += 1
        return super.accessibilityValue()
    }
}
