// SPDX-FileCopyrightText: 2026 AppKitTesting contributors
// SPDX-License-Identifier: MPL-2.0

import AppKit

extension Element {
    /// One semantic adjustment. The control decides how large a step should be.
    public enum Adjustment: String, CaseIterable, Sendable {
        /// Request one native increase. A slider can already be at its upper bound.
        case increment
        /// Request one native decrease. A slider can already be at its lower bound.
        case decrement
    }

    /// AppKit’s answer to a single slider adjustment. Verify the actual value
    /// and application effect separately, even when the answer is false.
    public struct AdjustmentResult: Equatable, Sendable {
        /// The native accessibility return flag. Never retry based on this flag.
        public let appKitReportedSuccess: Bool
    }

    /// Requests one adjustment and names AppKit’s raw response explicitly.
    /// The control may already have acted even if it reported failure.
    @discardableResult
    public func requestAdjustment(_ direction: Adjustment) throws -> AdjustmentResult {
        host?.remember("requestAdjustment")
        let (host, node) = try activationTarget()
        let selector =
            direction == .increment
            ? #selector(NSAccessibilityProtocol.accessibilityPerformIncrement)
            : #selector(NSAccessibilityProtocol.accessibilityPerformDecrement)
        guard let control = node.view as? NSSlider, atLookup.role == .slider,
            item === control || item === control.cell,
            Node.permits(selector, on: item)
        else {
            throw AppKitTestError(.unsupported, "Adjustment requires an accessible slider.")
        }
        try node.requireEnabled()
        try host.context().requireLocalTarget(control) {
            guard Node.permits(selector, on: item) else {
                throw AppKitTestError(.unsupported, "The slider denied the requested adjustment.")
            }
            try revalidateActivation(permitting: selector)
        }
        let reported = try host.deliver {
            direction == .increment
                ? item.accessibilityPerformIncrement() : item.accessibilityPerformDecrement()
        }
        return AdjustmentResult(appKitReportedSuccess: reported)
    }
}
