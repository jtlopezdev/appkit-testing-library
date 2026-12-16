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
        let disabled = try await locator.wait(for: .disabled)
        #expect(disabled.atLookup.checkState == .off)
        Task { @MainActor in pin.isEnabled = true }
        let ready = try await locator.wait(for: .enabled)
        try ready.press()
        let on = try await locator.wait(for: .checkState(.on), timeout: .zero)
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
        try await token.wait(for: .readyForEditing, timeout: .zero).focusForEditing()
        _ = try await token.wait(for: .focused, timeout: .zero)
        try host.typePrintableASCII("private")
        _ = try await token.wait(for: .value("private"), timeout: .zero)
        do {
            _ = try await token.wait(for: .value("classified"), timeout: .zero)
            Issue.record("Unexpected value")
        } catch let failure as AppKitTestError {
            #expect(failure.reason == .timedOut)
            #expect(failure.description.contains("Token"))
            #expect(failure.description.contains("focused"))
            #expect(!failure.description.contains("classified"))
            #expect(!failure.description.contains("private"))
        }
    }

    @Test func waitingForRemovalRequiresPresenceAndDoesNotIgnoreAmbiguity() async throws {
        let root = NSView()
        let host = try AppKitHost(root)
        defer { host.close() }
        let locator = host.byRole(.button, name: "Close")
        let empty = try await locator.waitForCount(0, timeout: .zero)
        #expect(empty.isEmpty)
        do {
            try await locator.waitForRemoval(timeout: .zero)
            Issue.record("A missing control cannot have been observed disappearing")
        } catch let failure as AppKitTestError {
            #expect(failure.reason == .missing)
        }
        let a = NSButton(title: "Close", target: nil, action: nil)
        let b = NSButton(title: "Close", target: nil, action: nil)
        root.addSubview(a)
        root.addSubview(b)
        let both = try await locator.waitForCount(2, timeout: .zero)
        #expect(both.count == 2)
        do {
            _ = try await locator.wait(for: .enabled, timeout: .zero)
            Issue.record("Ambiguous locator")
        } catch let failure as AppKitTestError {
            #expect(failure.reason == .ambiguous)
        }
        b.removeFromSuperview()
        Task { @MainActor in a.removeFromSuperview() }
        try await locator.waitForRemoval()
        #expect(try locator.all().isEmpty)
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
            _ = try await locator.wait(for: .enabled, timeout: .zero)
            Issue.record("Unexpected enabled match")
        } catch let error as AppKitTestError {
            #expect(error.reason == .timedOut)
            #expect(error.description.contains("disabled"))
        }
        do {
            _ = try await locator.waitForCount(2, timeout: .zero)
            Issue.record("Unexpected count")
        } catch let error as AppKitTestError {
            #expect(error.reason == .timedOut)
            #expect(error.description.contains("observed 1"))
        }
        group.isHidden = true
        do {
            _ = try await locator.waitForCount(0, timeout: .zero)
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
        let shown = try await count.wait(for: .value(expected), timeout: .zero)
        #expect(shown.atLookup.value == expected)
        do {
            _ = try await count.wait(for: .value(arabic ? "1" : "١"), timeout: .zero)
            Issue.record("Matched a number displayed with different digits")
        } catch let error as AppKitTestError {
            #expect(error.reason == .timedOut)
        }
        #expect(label.stringValue == expected)
        try host.checkIsolation()
    }
}
