// SPDX-FileCopyrightText: 2026 AppKitTesting contributors
// SPDX-License-Identifier: MPL-2.0

import Foundation

extension AppKitHost {
    /// Runs the operation once. Throws `.unresponsive` if any gap between
    /// main-actor samples exceeds the budget, including startup and final work.
    /// The sampler sleeps for a quarter of the budget, clamped to 1–10 ms.
    /// Other work on the main actor can also delay a sample. This measures
    /// scheduling during the operation, not rendering or input latency. It
    /// cannot interrupt blocked code. An operation error propagates unchanged.
    public func requireResponsiveness(
        maximumGap: Duration, _ operation: @MainActor () async throws -> Void
    ) async throws {
        try Task.checkCancellation()
        let interval = try Self.samplingInterval(maximumGap: maximumGap)
        try checkIsolation()
        let gaps = try await MainActorSampler().measure(every: interval, operation)
        try Task.checkCancellation()
        try checkIsolation()
        try gaps.require(maximumGap: maximumGap)
    }

    static func samplingInterval(maximumGap: Duration) throws -> Duration {
        guard maximumGap > .zero else {
            throw AppKitTestError(.unsupported, "The maximum sampling gap must be positive.")
        }
        return max(.milliseconds(1), min(.milliseconds(10), maximumGap / 4))
    }
}

@MainActor
private final class MainActorSampler {
    private var gaps = SchedulingGaps(start: .now)

    func measure(every interval: Duration, _ operation: @MainActor () async throws -> Void) async throws
        -> SchedulingGaps
    {
        // Return a value snapshot before scope exit cancels and joins the
        // sampler. An immediate operation may finish before its first sample.
        async let _ = sample(every: interval)
        try await operation()
        gaps.record(.now)
        return gaps
    }

    private func sample(every interval: Duration) async {
        while !Task.isCancelled {
            gaps.record(.now)
            do {
                try await Task.sleep(for: interval)
            } catch {
                return
            }
        }
    }
}

package struct SchedulingGaps {
    private var previous: ContinuousClock.Instant
    private var longest = Duration.zero

    package init(start: ContinuousClock.Instant) { previous = start }

    package mutating func record(_ instant: ContinuousClock.Instant) {
        longest = max(longest, instant - previous)
        previous = instant
    }

    package func require(maximumGap: Duration) throws {
        guard longest <= maximumGap else {
            throw AppKitTestError(
                .unresponsive, "Longest main-actor gap was \(longest), exceeding the limit of \(maximumGap).")
        }
    }
}
