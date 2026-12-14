// SPDX-FileCopyrightText: 2026 AppKitTesting contributors
// SPDX-License-Identifier: MPL-2.0

import AppKit

/// One semantic adjustment. The control decides how large a step should be.
public enum Adjustment: String, CaseIterable, Sendable {
    case increment, decrement
}

extension Element {
    /// Asks a native slider or stepper for one accessibility adjustment.
    /// The returned flag is AppKit's raw answer. A cell may return false after
    /// firing. Never retry on that basis. Assert the value and dependent UI.
    @discardableResult
    public func adjust(_ direction: Adjustment) throws -> Bool {
        let (host, node) = try live()
        let selector =
            direction == .increment
            ? #selector(NSAccessibilityProtocol.accessibilityPerformIncrement)
            : #selector(NSAccessibilityProtocol.accessibilityPerformDecrement)
        guard let control = node.view as? NSControl,
            (role == .incrementor && control is NSStepper) || (role == .slider && control is NSSlider),
            item === control || item === control.cell,
            Node.permits(selector, on: item)
        else {
            throw AppKitTestError(.unsupported, "Adjustment requires an accessible slider or stepper.")
        }
        try node.requireEnabled()
        try requireLocalTarget(control)
        let reported =
            direction == .increment
            ? item.accessibilityPerformIncrement() : item.accessibilityPerformDecrement()
        try host.checkIsolation()
        return reported
    }
}
