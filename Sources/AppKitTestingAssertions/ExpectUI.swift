// SPDX-FileCopyrightText: 2026 AppKitTesting contributors
// SPDX-License-Identifier: MPL-2.0

import AppKitTesting
import Testing

extension AppKitHost {
    /// Checks one expression once. A false or throwing check records a nonfatal
    /// Swift Testing issue at the caller and attaches a redacted host report.
    ///
    /// Use a synthetic literal for the expectation. Only the error category
    /// is included. Pass the measured layout to diagnose that exact snapshot
    /// even if the target has changed by the time the report is captured.
    /// No attachment is made for a passing condition or unrelated expectations.
    public func expectUI(
        _ expectation: StaticString, _ condition: @autoclosure () throws -> Bool,
        on target: Element? = nil, layout: Element.TextLayout? = nil,
        sourceLocation: SourceLocation = #_sourceLocation
    ) {
        if let failure = checkUI(expectation, condition, target, layout, sourceLocation) {
            Issue.record(failure, sourceLocation: sourceLocation)
        }
    }

    /// Checks a prerequisite once. A false or throwing condition attaches the same
    /// redacted report as `expectUI` and fails a Swift Testing requirement at the caller.
    /// Let the error propagate to stop the test before sending input to the wrong control.
    /// Use a synthetic literal for the expectation. Only the error category is included.
    public func requireUI(
        _ expectation: StaticString, _ condition: @autoclosure () throws -> Bool,
        on target: Element? = nil, layout: Element.TextLayout? = nil,
        sourceLocation: SourceLocation = #_sourceLocation
    ) throws {
        let failure = checkUI(expectation, condition, target, layout, sourceLocation)
        let prerequisiteMet = failure == nil
        try #require(prerequisiteMet, failure, sourceLocation: sourceLocation)
    }

    private func checkUI(
        _ expectation: StaticString, _ condition: () throws -> Bool,
        _ target: Element?, _ layout: Element.TextLayout?, _ sourceLocation: SourceLocation
    ) -> Comment? {
        let reason: String
        do {
            if try condition() { return nil }
            reason = "condition was false"
        } catch let error as AppKitTestError {
            reason = error.reason.rawValue
        } catch {
            reason = "observation threw"
        }
        let snapshot = layout.map { "Measured layout: \($0)\n" } ?? ""
        let report = snapshot + ((try? failureReport(for: target)) ?? "Host unavailable")
        let heading = "Expected \(expectation) (\(reason))."
        Attachment.record(heading + "\n" + report, named: "AppKit.txt", sourceLocation: sourceLocation)
        let summary = report.split(separator: "\n").prefix(12).joined(separator: "\n")
        return "\(heading)\n\(summary)"
    }
}
