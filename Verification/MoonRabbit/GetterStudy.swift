// SPDX-FileCopyrightText: 2026 AppKitTesting contributors
// SPDX-License-Identifier: MPL-2.0

import AppKit
import Testing

@testable import MoonRabbit

@MainActor
@Suite(.serialized)
struct GetterStudy {
    @Test func scenarios() async throws {
        let study = PhaseStudy()
        try await study.run("ax", schedules: ["bare", "format", "batch", "other"], trigger: inject)
        for site in ["ranges", "affinity"] {
            try await study.run(site, schedules: ["bare", "format", "hold"], trigger: inject)
        }
    }

    // The callback only injects a fault, after the original answer is formed.
    // Each control reads the same property explicitly with sampling off.
    private func inject(
        _ view: PrismTerminalView, _ site: String, _ sampled: Bool, _ write: @escaping @MainActor () -> Void
    ) {
        var calls = 0
        view.studyGetter = { key in
            guard key == site else { return }
            view.studyGetter = nil
            calls += 1
            write()
        }
        defer { view.studyGetter = nil }
        if site == "ax" {
            _ = view.accessibilitySelectedTextRange()
        } else {
            view.needsLayout = true
            if !sampled {
                if site == "ranges" { _ = view.selectedRanges } else { _ = view.selectionAffinity }
            }
        }
        #expect(calls == 1)
    }
}
