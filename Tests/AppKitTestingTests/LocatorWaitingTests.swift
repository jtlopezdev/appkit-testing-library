import AppKit
import AppKitTesting
import Testing

@MainActor
struct LocatorWaitingTests {
    @Test func waitsThroughAbsenceAndDisabledStateAndReturnsAFreshMatch() async throws {
        let root = NSView()
        let pin = NSButton(checkboxWithTitle: "Pin", target: nil, action: nil)
        pin.isEnabled = false
        let host = try AppKitHost(root)
        defer { host.close() }
        let locator = host.byRole(.checkBox, name: "Pin")
        Task { @MainActor in root.addSubview(pin) }
        let disabled = try await locator.wait { !$0.isEnabled }
        #expect(disabled.atLookup.checkState == .off)
        Task { @MainActor in pin.isEnabled = true }
        let ready = try await locator.wait(until: \.isEnabled)
        try ready.press()
        let on = try await locator.wait(timeout: .zero) { $0.checkState == .on }
        #expect(on.atLookup.isEnabled)
        #expect(!disabled.atLookup.isEnabled)
        #expect(pin.state == .on)
    }

    @Test func observesTheCurrentFocusAndValueWithoutPrintingItOnTimeout() async throws {
        let field = NSTextField(string: "")
        field.setAccessibilityLabel("Token")
        let host = try AppKitHost(field)
        defer { host.close() }
        let token = host.byRole(.textField, name: "Token")
        try await token.wait(timeout: .zero, until: \.isEligibleForEditing).focus()
        _ = try await token.wait(timeout: .zero, until: \.isFocused)
        try host.typePrintableASCII("private")
        _ = try await token.wait(timeout: .zero) { $0.value == "private" }
        do {
            _ = try await token.wait(timeout: .zero) { $0.value == "classified" }
            Issue.record("Unexpected value")
        } catch let failure as AppKitTestError {
            #expect(failure.reason == .timedOut)
            #expect(failure.description.contains("Token"))
            #expect(failure.description.contains("focused"))
            #expect(!failure.description.contains("classified"))
            #expect(!failure.description.contains("private"))
        }
    }

    @Test func hidingTheWholeFixtureCannotPassARemovalOrZeroCountWait() async throws {
        let root = NSView()
        root.addSubview(NSButton(title: "Retry", target: nil, action: nil))
        let host = try AppKitHost(root)
        defer { host.close() }
        let retry = host.byRole(.button, name: "Retry")
        let removal = await #expect(throws: AppKitTestError.self) {
            try await retry.waitForRemoval { _ in root.isHidden = true }
        }
        #expect(removal?.reason == .unsupported)
        #expect(root.isHidden)
        let zero = await #expect(throws: AppKitTestError.self) {
            try await retry.wait(forCount: 0, timeout: .zero)
        }
        #expect(zero?.reason == .unsupported)
    }

    @Test func countWaitReturnsObservationsAndUniqueHandleRejectsALaterDuplicate() async throws {
        let root = NSView()
        let first = NSButton(checkboxWithTitle: "Copy", target: nil, action: nil)
        root.addSubview(first)
        let host = try AppKitHost(root)
        defer { host.close() }
        let copy = host.byRole(.checkBox, name: "Copy")
        let single = try await copy.wait(timeout: .zero)
        let counted = try await copy.wait(forCount: 1, timeout: .zero)
        #expect(counted == [single.atLookup])
        let second = NSButton(checkboxWithTitle: "Copy", target: nil, action: nil)
        root.addSubview(second)
        expectFailure(.ambiguous) { try single.press() }
        #expect(first.state == .off)
        #expect(second.state == .off)
        first.state = .on
        Task { @MainActor in second.removeFromSuperview() }
        let remaining = try await copy.wait(forCount: 1)
        #expect(remaining.map(\.checkState) == [.on])
        #expect(counted.map(\.checkState) == [.off])
        try host.checkIsolation()
    }

    @Test func waitingForRemovalRequiresPresenceAndDoesNotIgnoreAmbiguity() async throws {
        let root = NSView()
        let host = try AppKitHost(root)
        defer { host.close() }
        let locator = host.byRole(.button, name: "Close")
        let empty = try await locator.wait(forCount: 0, timeout: .zero)
        #expect(empty.isEmpty)
        do {
            try await locator.waitForRemoval(timeout: .zero) { _ in
                Issue.record("A missing match must stop before the action")
            }
            Issue.record("A missing control cannot have been observed disappearing")
        } catch let failure as AppKitTestError {
            #expect(failure.reason == .missing)
        }
        let a = NSButton(title: "Close", target: nil, action: nil)
        let b = NSButton(title: "Close", target: nil, action: nil)
        root.addSubview(a)
        root.addSubview(b)
        let both = try await locator.wait(forCount: 2, timeout: .zero)
        #expect(both.count == 2)
        do {
            _ = try await locator.wait(timeout: .zero, until: \.isEnabled)
            Issue.record("Ambiguous locator")
        } catch let failure as AppKitTestError {
            #expect(failure.reason == .ambiguous)
        }
        let duplicate = await #expect(throws: AppKitTestError.self) {
            try await locator.waitForRemoval(timeout: .zero) { _ in
                Issue.record("An ambiguous match must stop before the action")
            }
        }
        #expect(duplicate?.reason == .ambiguous)
        b.removeFromSuperview()
        var calls = 0
        try await locator.waitForRemoval { _ in
            calls += 1
            Task { @MainActor in a.removeFromSuperview() }
        }
        #expect(calls == 1)
        #expect(try locator.all().isEmpty)
    }

    @Test func synchronousRemovalIsObservedAfterExactlyOneNativePress() async throws {
        let root = RemovalPanel()
        let host = try AppKitHost(root)
        defer { host.close() }
        let remove = host.byRole(.button, name: "Remove")
        try await remove.waitForRemoval(timeout: .zero) { button in
            try button.press()
        }
        #expect(root.removals == 1)
        #expect(try remove.atMostOne() == nil)
        #expect(try host.byRole(.staticText, name: "Remaining").read().value == "Remaining")
        try host.checkIsolation()
    }

    @Test func removalNeverReplaysAnActionOrAcceptsALookalikeReplacement() async throws {
        let root = RemovalPanel()
        let host = try AppKitHost(root)
        defer { host.close() }
        let remove = host.byRole(.button, name: "Remove")
        let failure = await #expect(throws: AppKitTestError.self) {
            try await remove.waitForRemoval(timeout: .milliseconds(20)) { button in
                try button.press()
                root.installButton()
            }
        }
        #expect(failure?.reason == .timedOut)
        #expect(root.removals == 1)
        _ = try remove.exactlyOne()
    }

    @Test func cancellationStopsRemovalBeforeThePressAndHostLossCannotPass() async throws {
        let root = RemovalPanel()
        let host = try AppKitHost(root)
        defer { host.close() }
        let remove = host.byRole(.button, name: "Remove")
        let task = Task { @MainActor in
            try await remove.waitForRemoval { try $0.press() }
        }
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(root.removals == 0)
        let failure = await #expect(throws: AppKitTestError.self) {
            try await remove.waitForRemoval { _ in host.close() }
        }
        #expect(failure?.reason == .closed)
    }

    @Test func removalValidatesTheTimeoutAndPropagatesErrorsEvenAfterDelivery() async throws {
        struct Refused: Error {}
        let root = RemovalPanel()
        let host = try AppKitHost(root)
        defer { host.close() }
        let remove = host.byRole(.button, name: "Remove")
        let failure = await #expect(throws: AppKitTestError.self) {
            try await remove.waitForRemoval(timeout: .seconds(-1)) { try $0.press() }
        }
        #expect(failure?.reason == .unsupported)
        #expect(root.removals == 0)
        await #expect(throws: Refused.self) {
            try await remove.waitForRemoval { button in
                try button.press()
                throw Refused()
            }
        }
        #expect(root.removals == 1)
    }

    @Test func timeoutIdentifiesTheRowByItsStructuralFilters() async throws {
        let root = NSView()
        for name in ["Ada", "Grace"] {
            let row = NSView()
            row.setAccessibilityElement(true)
            row.setAccessibilityRole(.group)
            row.addSubview(NSTextField(labelWithString: name))
            let field = NSTextField(string: "private")
            field.setAccessibilityLabel("Notes")
            row.addSubview(field)
            let edit = NSButton(title: "Edit", target: nil, action: nil)
            edit.isEnabled = false
            row.addSubview(edit)
            root.addSubview(row)
        }
        let host = try AppKitHost(root)
        defer { host.close() }
        for name in ["Ada", "Grace"] {
            let row = try host.byRole(.group)
                .withChild(.staticText, name: name)
                .withDescendant(.textField, name: "Notes")
                .exactlyOne()
            let edit = host.byRole(.button, name: "Edit", within: row)
            let failure = await #expect(throws: AppKitTestError.self) {
                try await edit.wait(timeout: .zero, until: \.isEnabled)
            }
            #expect(failure?.reason == .timedOut)
            let heading = try #require(failure?.description.split(separator: "\n").first)
            #expect(heading.contains("within AXGroup with child AXStaticText named \"\(name)\""))
            #expect(heading.contains("with descendant AXTextField named \"Notes\""))
            #expect(failure?.description.contains("private") == false)
        }
        try host.checkIsolation()
    }

    @Test func timeoutsReportLastStateAndCountWhileStaleScopesStopImmediately() async throws {
        let group = NSView()
        group.setAccessibilityElement(true)
        group.setAccessibilityRole(.group)
        let button = NSButton(title: "Play", target: nil, action: nil)
        button.isEnabled = false
        group.addSubview(button)
        let host = try AppKitHost(group)
        defer { host.close() }
        let locator = host.byRole(.button, within: try host.byRole(.group).exactlyOne())
        do {
            _ = try await locator.wait(timeout: .zero, until: \.isEnabled)
            Issue.record("Unexpected enabled match")
        } catch let error as AppKitTestError {
            #expect(error.reason == .timedOut)
            #expect(error.description.contains("disabled"))
        }
        do {
            _ = try await locator.wait(forCount: 2, timeout: .zero)
            Issue.record("Unexpected count")
        } catch let error as AppKitTestError {
            #expect(error.reason == .timedOut)
            #expect(error.description.contains("observed 1"))
        }
        group.isHidden = true
        do {
            _ = try await locator.wait(forCount: 0, timeout: .zero)
            Issue.record("A stale scope is not an empty list")
        } catch let error as AppKitTestError {
            #expect(error.reason == .stale)
        }
    }

    @Test(arguments: [false, true])
    func waitingForAFormattedCountChecksTheDisplayedDigits(arabic: Bool) async throws {
        let label = NSTextField(labelWithString: "0")
        label.setAccessibilityIdentifier("completed")
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: arabic ? "ar_EG@numbers=arab" : "en_US@numbers=latn")
        formatter.numberStyle = .decimal
        label.formatter = formatter
        let host = try AppKitHost(label)
        defer { host.close() }
        let count = host.byRole(.staticText, identifier: "completed")
        label.integerValue = 1
        let expected = arabic ? "١" : "1"
        try #require(label.stringValue == expected)
        let shown = try await count.wait(timeout: .zero) { $0.value == expected }
        #expect(shown.atLookup.value == expected)
        do {
            _ = try await count.wait(timeout: .zero) { $0.value == (arabic ? "1" : "١") }
            Issue.record("Matched a number displayed with different digits")
        } catch let error as AppKitTestError {
            #expect(error.reason == .timedOut)
        }
        #expect(label.stringValue == expected)
        try host.checkIsolation()
    }
}

private final class RemovalPanel: NSView {
    private(set) var removals = 0

    init() {
        super.init(frame: .zero)
        addSubview(NSTextField(labelWithString: "Remaining"))
        installButton()
    }

    required init?(coder: NSCoder) { nil }

    func installButton() {
        addSubview(NSButton(title: "Remove", target: self, action: #selector(removeButton)))
    }

    @objc private func removeButton(_ sender: NSButton) {
        removals += 1
        sender.removeFromSuperview()
    }
}
