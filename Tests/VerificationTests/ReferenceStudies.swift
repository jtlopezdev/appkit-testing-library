// SPDX-FileCopyrightText: 2026 AppKitTesting contributors
// SPDX-License-Identifier: MPL-2.0

import Testing

// Keep these measurements off each other's clocks. While a field or button
// waits for an AppKit callback, a sibling study can otherwise run hundreds
// of layout and input checks on the main actor.
@Suite(.serialized)
enum ReferenceStudies {
    @MainActor struct HiddenDriver {}
    @MainActor struct HiddenCaretTests {}
    @MainActor struct HiddenCheckboxTests {}
    @MainActor struct HiddenFittedTests {}
}

typealias HiddenDriver = ReferenceStudies.HiddenDriver
