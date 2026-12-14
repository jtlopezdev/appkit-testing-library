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
        // The exposure lasts for one read. Leave enough time for three
        // samples even when other suites occupy the main actor under TSan.
        let failure = await #expect(throws: AppKitTestError.self) {
            try await retry.requireAbsence(for: .seconds(30))
        }
        #expect(failure?.reason == .unexpectedMatch)
        #expect(failure?.description.contains("Retry") == true)
        #expect(failure?.candidates.map(\.name) == ["Retry"])
        #expect(group.reads == 3)
        #expect(try retry.query() == nil)
        #expect(group.reads == 4)
        try host.checkIsolation()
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

extension AbsenceTests {
    @Test func aChildSharedAcrossGroupsCannotDisappearFromTheSecondScope() async throws {
        let root = SampledGroup()
        let first = SampledGroup()
        let second = SampledGroup()
        first.setAccessibilityIdentifier("first")
        second.setAccessibilityIdentifier("second")
        root.addSubview(first)
        root.addSubview(second)
        let button = NSButton(title: "Retry", target: nil, action: nil)
        second.addSubview(button)
        let cell = try #require(button.cell)
        root.childrenAtRead = { _ in [first, second] }
        first.childrenAtRead = { _ in [cell] }
        second.childrenAtRead = { _ in [cell] }
        let host = try AppKitHost(root)
        defer { host.close() }

        let scope = try host.getByRole(.group, identifier: "second")
        let retry = host.byRole(.button, name: "Retry", within: scope)
        #expect(try host.queryByRole(.button)?.name == "Retry")
        #expect(try host.queryAllByRole(.button).count == 1)
        expectFailure(.unsupported) { try host.requireCompleteTree() }
        expectFailure(.unsupported) { _ = try retry.query() }
        expectFailure(.unsupported) { _ = try retry.all() }
        let absent = await #expect(throws: AppKitTestError.self) {
            try await retry.requireAbsence(for: .zero)
        }
        #expect(absent?.reason == .unsupported)
        let zero = await #expect(throws: AppKitTestError.self) {
            try await retry.waitForCount(0, timeout: .zero)
        }
        #expect(zero?.reason == .unsupported)

        first.childrenAtRead = { _ in [] }
        second.childrenAtRead = { _ in [cell, cell] }
        try host.requireCompleteTree()
        #expect(try retry.all().count == 1)
        let present = await #expect(throws: AppKitTestError.self) {
            try await retry.requireAbsence(for: .zero)
        }
        #expect(present?.reason == .unexpectedMatch)

        // A second link arriving after the initial match is not removal.
        first.reads = 0
        first.childrenAtRead = { $0 == 1 ? [] : [cell] }
        let removed = await #expect(throws: AppKitTestError.self) {
            try await retry.waitForRemoval(timeout: .zero)
        }
        #expect(removed?.reason == .unsupported)
        #expect(first.reads == 2)
        try host.checkIsolation()
    }
}
