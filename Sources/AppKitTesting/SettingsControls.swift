// SPDX-FileCopyrightText: 2026 AppKitTesting contributors
// SPDX-License-Identifier: MPL-2.0

import AppKit

/// One semantic adjustment. The control decides how large a step should be.
public enum Adjustment: String, CaseIterable, Sendable {
    /// Request one native increase. A slider can already be at its upper bound.
    case increment
    /// Request one native decrease. A slider can already be at its lower bound.
    case decrement
}

extension Element {
    /// Asks a native slider for one accessibility adjustment.
    /// The returned flag is AppKit's raw answer. A cell may return false after
    /// firing. Never retry on that basis. Assert the value and dependent UI.
    @discardableResult
    public func adjust(_ direction: Adjustment) throws -> Bool {
        let (host, node) = try activationTarget()
        let selector =
            direction == .increment
            ? #selector(NSAccessibilityProtocol.accessibilityPerformIncrement)
            : #selector(NSAccessibilityProtocol.accessibilityPerformDecrement)
        guard let control = node.view as? NSSlider, role == .slider,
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
        return try host.deliver {
            direction == .increment
                ? item.accessibilityPerformIncrement() : item.accessibilityPerformDecrement()
        }
    }
}
