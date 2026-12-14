import AppKit
import AppKitTesting
import Testing

@MainActor
struct AbsenceTests {
    @Test func samplesUntilTheIntervalEndsWhileZeroMakesOneRead() async throws {
        let group = SampledGroup()
        let host = try AppKitHost(group)
        defer { host.close() }
        let warning = host.byRole(.staticText, name: "Warning")
        group.reads = 0
        try await warning.requireAbsence(for: .zero)
        #expect(group.reads == 1)
        group.reads = 0
        let started = ContinuousClock.now
        try await warning.requireAbsence(for: .milliseconds(15))
        #expect(ContinuousClock.now - started >= .milliseconds(15))
        #expect(group.reads >= 2)
        try host.checkIsolation()
    }

    @Test func failsOnTheFirstMatchingSampleEvenIfTheNextReadWouldBeClear() async throws {
        let group = SampledGroup()
        let button = NSButton(title: "Retry", target: nil, action: nil)
        group.addSubview(button)
        let cell = try #require(button.cell)
        let host = try AppKitHost(group)
        defer { host.close() }
        let retry = host.byRole(.button, name: "Retry")
        group.reads = 0
        group.childrenAtRead = { $0 == 3 ? [cell] : [] }
        let failure = await #expect(throws: AppKitTestError.self) {
            try await retry.requireAbsence(for: .seconds(2))
        }
        #expect(failure?.reason == .unexpectedMatch)
        #expect(failure?.description.contains("Retry") == true)
        #expect(failure?.candidates.map(\.name) == ["Retry"])
        #expect(group.reads == 3)
        #expect(try retry.query() == nil)
    }

    @Test func aPositiveDurationAlwaysIncludesAFinalSample() async throws {
        let group = SampledGroup()
        let box = NSButton(checkboxWithTitle: "Keep", target: nil, action: nil)
        group.addSubview(box)
        let cell = try #require(box.cell)
        let host = try AppKitHost(group)
        defer { host.close() }
        group.reads = 0
        group.childrenAtRead = { $0 == 1 ? [] : [cell] }
        let failure = await #expect(throws: AppKitTestError.self) {
            try await host.byRole(.group).withChild(.checkBox, name: "Keep")
                .requireAbsence(for: .nanoseconds(1))
        }
        #expect(failure?.reason == .unexpectedMatch)
        #expect(group.reads == 2)
        #expect(box.state == .off)
    }

    @Test func immediateDuplicatesAreEvidenceAndDiagnosticsOmitEditableValues() async throws {
        let fields = (0..<2).map { index in
            let field = NSTextField(string: "private")
            field.setAccessibilityLabel("Key")
            field.setAccessibilityIdentifier("key-\(index)")
            field.isEnabled = false
            return field
        }
        let host = try AppKitHost(NSStackView(views: fields))
        defer { host.close() }
        let failure = await #expect(throws: AppKitTestError.self) {
            try await host.byRole(.textField, name: "Key").requireAbsence(for: .zero)
        }
        #expect(failure?.reason == .unexpectedMatch)
        #expect(failure?.candidates.map(\.identifier) == ["key-0", "key-1"])
        #expect(failure?.candidates.allSatisfy { $0.suggestedQuery == nil && !$0.isEnabled } == true)
        #expect(failure?.description.contains("private") == false)
    }

    @Test func refusesAnEmptyOrCyclicTreeAndANegativeInterval() async throws {
        let group = SampledGroup()
        let host = try AppKitHost(group)
        defer { host.close() }
        let retry = host.byRole(.button)
        let negative = await #expect(throws: AppKitTestError.self) {
            try await retry.requireAbsence(for: .seconds(-1))
        }
        #expect(negative?.reason == .unsupported)
        group.isHidden = true
        let empty = await #expect(throws: AppKitTestError.self) {
            try await retry.requireAbsence(for: .zero)
        }
        #expect(empty?.reason == .unsupported)
        group.isHidden = false
        group.childrenAtRead = { [unowned group] _ in [group] }
        let cycle = await #expect(throws: AppKitTestError.self) {
            try await retry.requireAbsence(for: .zero)
        }
        #expect(cycle?.reason == .unsupported)
    }

    @Test func anExplicitScopeCanBeEmptyButCannotDisappearOrHideOpaqueChildren() async throws {
        let group = SampledGroup()
        let table = OpaqueTable()
        let host = try AppKitHost(NSStackView(views: [group, table]))
        defer { host.close() }
        let partial = await #expect(throws: AppKitTestError.self) {
            try await host.byRole(.button).requireAbsence(for: .zero)
        }
        #expect(partial?.reason == .unsupported)
        let scope = try host.getByRole(.group, name: "Panel")
        let scoped = host.byRole(.button, within: scope)
        try await scoped.requireAbsence(for: .zero)
        group.isHidden = true
        let stale = await #expect(throws: AppKitTestError.self) {
            try await scoped.requireAbsence(for: .zero)
        }
        #expect(stale?.reason == .stale)
    }

    @Test func losingTheHostOnTheFinalReadIsNotAbsence() async throws {
        let group = SampledGroup()
        let host = try AppKitHost(group)
        defer { host.close() }
        group.reads = 0
        group.childrenAtRead = { [weak host] count in
            if count == 2 { host?.close() }
            return []
        }
        let failure = await #expect(throws: AppKitTestError.self) {
            try await host.byRole(.button).requireAbsence(for: .nanoseconds(1))
        }
        #expect(failure?.reason == .closed)
    }

    @Test func cancellationBeforeOrDuringTheReadWinsOverSuccess() async throws {
        let group = SampledGroup()
        let host = try AppKitHost(group)
        defer { host.close() }
        let retry = host.byRole(.button)
        group.reads = 0
        let before = Task { @MainActor in try await retry.requireAbsence(for: .zero) }
        before.cancel()
        await #expect(throws: CancellationError.self) { try await before.value }
        #expect(group.reads == 0)
        group.childrenAtRead = { _ in
            withUnsafeCurrentTask { $0?.cancel() }
            return []
        }
        let during = Task { @MainActor in try await retry.requireAbsence(for: .zero) }
        await #expect(throws: CancellationError.self) { try await during.value }
        #expect(group.reads == 1)
    }
}

private final class OpaqueTable: NSTableView {
    override func accessibilityChildren() -> [Any]? { [NSObject()] }
}

private final class SampledGroup: NSView {
    var reads = 0
    var childrenAtRead: (Int) -> [Any] = { _ in [] }

    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .group }
    override func accessibilityLabel() -> String? { "Panel" }
    override func accessibilityChildren() -> [Any]? {
        reads += 1
        return childrenAtRead(reads)
    }
}
