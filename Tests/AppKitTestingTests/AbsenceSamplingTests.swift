import AppKit
import AppKitTesting
import Testing

/// Compare the producer's history with actual accessibility reads. Timing is
/// an observation. Only the consistency of the evidence is a test requirement.
@MainActor
struct AbsenceSamplingTests {
    private enum Mode: String, CaseIterable {
        case ordinary, responsiveness, bounded16, bounded8, bounded4
        var sampleBudget: Duration? {
            switch self {
            case .ordinary, .responsiveness: nil
            case .bounded16: .milliseconds(16)
            case .bounded8: .milliseconds(8)
            case .bounded4: .milliseconds(4)
            }
        }
    }
    private enum Outcome { case detected, overrun, missed, clear, outside }
    private let interval = Duration.milliseconds(48)

    @Test(arguments: [false, true])
    func compareSamplesWithTheLifetimeOfAWarning(yieldBeforePress: Bool) async throws {
        let extended = ProcessInfo.processInfo.environment["APPKIT_TESTING_SAMPLING"] == "1"
        let durations = extended ? [0, 1, 2, 5, 10, 15, 25] : [0, 10]
        let rounds = extended ? 4 : 1
        let offsets = extended ? 10 : 1
        var trials = 0
        for duration in durations {
            var counts: [Mode: [Outcome: Int]] = [:]
            var longestMiss: [Mode: Duration] = [:]
            for round in 0..<rounds {
                for index in 0..<offsets {
                    let phase = (index * 7 + round * 3) % 10
                    let modes = Mode.allCases
                    for step in modes.indices {
                        let mode = modes[(index + round + step) % modes.count]
                        let panel = WarningPanel(duration: duration, delay: phase)
                        let result = try await observe(panel, mode: mode, yieldBeforePress: yieldBeforePress)
                        counts[mode, default: [:]][result, default: 0] += 1
                        if result == .missed, let span = panel.lifetime {
                            longestMiss[mode] = max(
                                longestMiss[mode] ?? .zero, span.upperBound - span.lowerBound)
                        }
                        trials += 1
                    }
                }
            }
            for mode in Mode.allCases {
                let results = try #require(counts[mode])
                try #require(results.values.reduce(0, +) == rounds * offsets)
                if extended {
                    print(
                        "MEASURE  yieldBeforePress=\(yieldBeforePress) \(mode.rawValue) \(duration) ms, "
                            + "detected \(results[.detected, default: 0]), "
                            + "missed \(results[.missed, default: 0]), overrun \(results[.overrun, default: 0]), "
                            + "clear \(results[.clear, default: 0]), outside \(results[.outside, default: 0]), "
                            + "longest miss \(longestMiss[mode, default: .zero])"
                    )
                }
            }
        }
        #expect(trials == (extended ? 1400 : 10))
    }

    private func observe(_ panel: WarningPanel, mode: Mode, yieldBeforePress: Bool) async throws -> Outcome {
        let host = try AppKitHost(panel)
        defer {
            panel.event?.cancel()
            host.close()
        }
        let warning = host.byRole(.staticText, name: "Problem")
        let save = try host.byRole(.button, name: "Save").exactlyOne()
        // Allow one opportunity for setup work before the action in half the
        // trials. Never deliberately postpone observation after the press.
        if yieldBeforePress { await Task.yield() }
        try save.press(requiringCenterHit: true)
        let event = try #require(panel.event)
        panel.observing = true
        var failure: AppKitTestError?
        do {
            switch mode {
            case .ordinary:
                try await warning.requireAbsence(for: interval)
            case .responsiveness:
                try await host.requireResponsiveness(maximumGap: .milliseconds(8)) {
                    try await warning.requireAbsence(for: interval)
                }
            case .bounded16, .bounded8, .bounded4:
                let budget = try #require(mode.sampleBudget)
                try await warning.requireAbsence(for: interval, maximumSampleGap: budget)
            }
        } catch let error as AppKitTestError {
            guard error.reason == .unresponsive || error.reason == .unexpectedMatch else { throw error }
            failure = error
        }
        panel.observing = false
        try await event.value
        try host.checkIsolation()
        try #require(panel.presses == 1 && panel.warning.isHidden)
        try #require((panel.duration == 0) == (panel.lifetime == nil))
        let samples = panel.samples
        let first = try #require(samples.first)
        let last = try #require(samples.last)
        let observed = samples.contains { panel.lifetime?.contains($0) == true }
        try #require((failure?.reason == .unexpectedMatch) == observed)
        if observed {
            try #require(failure?.candidates.map(\.name) == ["Problem"])
            return .detected
        }
        try #require(samples.count >= 2)
        if failure?.reason == .unresponsive {
            try #require(mode != .ordinary)
            return .overrun
        }
        if let budget = mode.sampleBudget {
            for (previous, next) in zip(samples, samples.dropFirst()) {
                try #require(next - previous <= budget)
            }
        }
        guard let visible = panel.lifetime else { return .clear }
        guard visible.overlaps(first..<last) else { return .outside }
        if let budget = mode.sampleBudget {
            try #require(visible.upperBound - visible.lowerBound <= budget)
        }
        return .missed
    }
}

private final class WarningPanel: NSView {
    private let save = NSButton(title: "Save", target: nil, action: nil)
    let warning = NSTextField(labelWithString: "Problem")
    let duration: Int
    let delay: Int
    var observing = false
    var presses = 0
    var samples: [ContinuousClock.Instant] = []
    var lifetime: Range<ContinuousClock.Instant>?
    var event: Task<Void, Error>?

    init(duration: Int, delay: Int) {
        self.duration = duration
        self.delay = delay
        super.init(frame: .zero)
        save.frame = NSRect(x: 20, y: 25, width: 120, height: 28)
        warning.frame = NSRect(x: 20, y: 75, width: 180, height: 26)
        warning.isHidden = true
        save.target = self
        save.action = #selector(submit)
        addSubview(save)
        addSubview(warning)
    }

    required init?(coder: NSCoder) { nil }

    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .group }

    override func accessibilityChildren() -> [Any]? {
        if observing { samples.append(.now) }
        return warning.isHidden ? [save] : [save, warning]
    }

    @objc private func submit(_ sender: NSButton) {
        presses += 1
        event = Task { @MainActor in
            guard duration > 0 else { return }
            try await Task.sleep(for: .milliseconds(delay))
            warning.isHidden = false
            let start = ContinuousClock.now
            try #require(!warning.isHiddenOrHasHiddenAncestor && warning.window === window)
            try await Task.sleep(for: .milliseconds(duration))
            warning.isHidden = true
            lifetime = start..<ContinuousClock.now
        }
    }
}
