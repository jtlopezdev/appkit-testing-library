import AppKit
import AppKitTesting
import Testing

@MainActor
@Suite(.serialized)
struct WaitingTests {
    @Test func yieldsForMainActorWorkAndObservesTheUpdatedTree() async throws {
        let message = NSTextField(labelWithString: "Working")
        let host = try AppKitHost(message)
        defer { host.close() }
        Task { @MainActor in message.stringValue = "Saved" }
        let match = try await host.byRole(.staticText, name: "Saved").wait(timeout: .seconds(2))
        #expect(match.atLookup.value == "Saved")
    }

    @Test func immediateMatchNeedsNoSleep() async throws {
        let host = try AppKitHost(NSButton(title: "Save", target: nil, action: nil))
        defer { host.close() }
        let result = try await host.byRole(.button, name: "Save").wait(timeout: .zero)
        #expect(result.atLookup.name == "Save")
    }

    @Test func timeoutDescribesTheLastTree() async throws {
        let host = try AppKitHost(NSTextField(labelWithString: "Still pending"))
        defer { host.close() }
        do {
            _ = try await host.byRole(.button, name: "Continue").wait(timeout: .zero)
            Issue.record("Unexpected success")
        } catch let error as AppKitTestError {
            #expect(error.reason == .timedOut)
            #expect(error.description.contains("Continue"))
            #expect(error.description.contains("Still pending"))
        }
    }

    @Test func duplicatesFailImmediatelyEvenWhenTheyWillDisappear() async throws {
        let first = NSButton(title: "Save", target: nil, action: nil)
        let second = NSButton(title: "Save", target: nil, action: nil)
        let host = try AppKitHost(NSStackView(views: [first, second]))
        defer { host.close() }
        Task { @MainActor in first.isHidden = true }
        do {
            _ = try await host.byRole(.button, name: "Save").wait()
            Issue.record("A duplicate was silently skipped")
        } catch let error as AppKitTestError {
            #expect(error.reason == .ambiguous)
        }
    }

    @Test func cancellationWinsEvenIfAlreadySatisfied() async throws {
        let host = try AppKitHost(NSButton(title: "Done", target: nil, action: nil))
        defer { host.close() }
        let task = Task { @MainActor in
            _ = try await host.byRole(.button).wait()
        }
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
    }

    @Test func canWaitForAnObservableStateAndPropagatesErrors() async throws {
        let button = NSButton(title: "Send", target: nil, action: nil)
        button.isEnabled = false
        let host = try AppKitHost(button)
        defer { host.close() }
        Task { @MainActor in button.isEnabled = true }
        try await host.waitUntil("Send becomes enabled") {
            try host.byRole(.button, name: "Send").read().isEnabled
        }
        enum Problem: Error { case unexpected }
        await #expect(throws: Problem.unexpected) {
            try await host.waitUntil("does not swallow errors") { throw Problem.unexpected }
        }
    }
}

extension WaitingTests {
    @Test func samplesAgainWhenTheInitialReadSpansTheEntireInterval() async throws {
        let host = try AppKitHost(NSView())
        defer { host.close() }
        var reads = 0
        try await host.waitUntil("a separate final observation", timeout: .nanoseconds(1)) {
            reads += 1
            return reads == 2
        }
        #expect(reads == 2)
    }

    @Test func inspectsTheFinalIntervalAndHonorsCancellationDuringAPredicate() async throws {
        let host = try AppKitHost(NSView())
        defer { host.close() }
        var reads = 0
        try await host.waitUntil("one final observation", timeout: .milliseconds(8)) {
            reads += 1
            return reads == 2
        }
        #expect(reads == 2)
        let task = Task { @MainActor in
            try await host.waitUntil("canceled before delivery") {
                withUnsafeCurrentTask { $0?.cancel() }
                return true
            }
        }
        await #expect(throws: CancellationError.self) { try await task.value }
    }
}
