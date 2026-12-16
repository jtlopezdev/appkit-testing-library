import AppKit
import AppKitTesting
import Testing

@MainActor
struct ResponsivenessTests {
    @Test func measuresTheLargestGapWithAnInclusiveBudget() throws {
        let start = ContinuousClock.now
        var gaps = SchedulingGaps(start: start)
        gaps.record(start + .milliseconds(250))
        gaps.record(start + .milliseconds(350))
        try gaps.require(maximumGap: .milliseconds(250))
        let message = expectFailure(.unresponsive) {
            try gaps.require(maximumGap: .milliseconds(249))
        }
        #expect(message.contains(String(describing: Duration.milliseconds(250))))
        #expect(message.contains(String(describing: Duration.milliseconds(249))))
        // Total elapsed time can exceed the budget while every gap fits.
        gaps.record(start + .milliseconds(600))
        try gaps.require(maximumGap: .milliseconds(250))
        gaps.record(start + .milliseconds(851))
        expectFailure(.unresponsive) { try gaps.require(maximumGap: .milliseconds(250)) }
    }

    @Test func aBlockingButtonActionIsDetectedEvenAtEitherEndAndNeverRetried() async throws {
        let target = BlockingTarget()
        let button = NSButton(title: "Save", target: target, action: #selector(BlockingTarget.save))
        let host = try AppKitHost(button)
        defer { host.close() }
        let save = try host.byRole(.button, name: "Save").exactlyOne()
        for (waitBefore, waitAfter) in [(false, false), (false, true), (true, false), (true, true)] {
            let prior = target.saves
            let failure = await #expect(throws: AppKitTestError.self) {
                try await host.requireResponsiveness(maximumGap: .milliseconds(20)) {
                    if waitBefore { try await Task.sleep(for: .milliseconds(10)) }
                    try save.press()
                    if waitAfter { try await Task.sleep(for: .milliseconds(10)) }
                }
            }
            #expect(failure?.reason == .unresponsive)
            #expect(target.saves == prior + 1)
        }
    }

    @Test func invalidBudgetsAndClosedHostsRejectTheOperation() async throws {
        let host = try AppKitHost(NSView())
        defer { host.close() }
        var attempts = 0
        for budget: Duration in [.zero, .milliseconds(-1)] {
            let failure = await #expect(throws: AppKitTestError.self) {
                try await host.requireResponsiveness(maximumGap: budget) { attempts += 1 }
            }
            #expect(failure?.reason == .unsupported)
        }
        host.close()
        let failure = await #expect(throws: AppKitTestError.self) {
            try await host.requireResponsiveness(maximumGap: .seconds(1)) { attempts += 1 }
        }
        #expect(failure?.reason == .closed)
        #expect(attempts == 0)
    }

    @Test func anOperationErrorSurvivesAnOverrun() async throws {
        enum Problem: Error { case expected }
        let host = try AppKitHost(NSView())
        defer { host.close() }
        await #expect(throws: Problem.expected) {
            try await host.requireResponsiveness(maximumGap: .nanoseconds(1)) {
                try await Task.sleep(for: .milliseconds(5))
                throw Problem.expected
            }
        }
        try await host.requireResponsiveness(maximumGap: .seconds(1)) {}
    }

    @Test func cancellationIsCheckedBeforeAndAfterTheOperation() async throws {
        let host = try AppKitHost(NSView())
        defer { host.close() }
        var attempts = 0
        let before = Task { @MainActor in
            try await host.requireResponsiveness(maximumGap: .seconds(1)) { attempts += 1 }
        }
        before.cancel()
        await #expect(throws: CancellationError.self) { try await before.value }
        #expect(attempts == 0)

        let (started, signal) = AsyncStream<Void>.makeStream()
        let during = Task { @MainActor in
            defer { signal.finish() }
            try await host.requireResponsiveness(maximumGap: .seconds(1)) {
                attempts += 1
                signal.yield(())
                try? await Task.sleep(for: .seconds(5))
            }
        }
        for await _ in started { break }
        during.cancel()
        await #expect(throws: CancellationError.self) { try await during.value }
        #expect(attempts == 1)
    }

    @Test func aFastOperationMustStillRespectIsolation() async throws {
        let view = NSView()
        let host = try AppKitHost(view)
        defer { host.close() }
        let failure = await #expect(throws: AppKitTestError.self) {
            try await host.requireResponsiveness(maximumGap: .seconds(1)) {
                view.window?.orderFront(nil)
            }
        }
        #expect(failure?.reason == .isolation)
        #expect(view.window?.isVisible == false)
    }
}

@MainActor
private final class BlockingTarget: NSObject {
    var saves = 0
    @objc func save() {
        saves += 1
        Thread.sleep(forTimeInterval: 0.05)
    }
}
