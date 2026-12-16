// SPDX-FileCopyrightText: 2026 AppKitTesting contributors
// SPDX-License-Identifier: MPL-2.0

import AppKit

extension AppKitHost {
    /// Describes an exact, reusable query. The hierarchy is read only on resolution.
    public func byRole(
        _ role: NSAccessibility.Role, name: String? = nil, subrole: NSAccessibility.Subrole? = nil,
        identifier: String? = nil, within scope: Element? = nil
    ) -> Locator {
        Locator(host: self, query: Query(role, name, subrole, identifier, scope))
    }
}

/// Resolves fresh matches on each read. A returned `Element` keeps its original
/// identity, as does an explicit `within:` scope. No interaction is replayed.
/// Scopes and relative filters require a tree without cycles or conflicting parents.
@MainActor
public struct Locator {
    private let host: AppKitHost
    private let lookup: Query

    init(host: AppKitHost, query: Query) {
        self.host = host
        lookup = query
    }

    /// Requires an immediate accessibility child. Use this on a row or group
    /// to avoid matching an outer container spanning unrelated controls.
    public func withChild(
        _ role: NSAccessibility.Role, name: String? = nil, subrole: NSAccessibility.Subrole? = nil,
        identifier: String? = nil
    ) -> Self {
        var query = lookup
        query.children.append(Pattern(role: role, subrole: subrole, name: name, identifier: identifier))
        return Locator(host: host, query: query)
    }

    /// Requires a descendant at any depth. Multiple conditions can be met in
    /// separate subtrees of a common ancestor. Prefer `withChild` for repeated rows.
    public func withDescendant(
        _ role: NSAccessibility.Role, name: String? = nil, subrole: NSAccessibility.Subrole? = nil,
        identifier: String? = nil
    ) -> Self {
        var query = lookup
        query.descendants.append(Pattern(role: role, subrole: subrole, name: name, identifier: identifier))
        return Locator(host: host, query: query)
    }

    /// A state sampled from one fresh match. `enabled` uses the same AX and
    /// native checks as `ElementObservation.isEnabled`. `readyForEditing` requires an editable,
    /// enabled text field or an editable text view. Actual focus can still fail.
    public enum State: Sendable {
        /// Exactly one match is present, regardless of enabled state.
        case present
        /// The match reports that it is enabled.
        case enabled
        /// The match reports that it is disabled. Check editability separately for text views.
        case disabled
        /// The matched view or its active field editor holds keyboard focus.
        case focused
        /// The match is an editable text view or an enabled, editable text field.
        case readyForEditing
        /// The checkbox, switch or radio button reports the requested state.
        case checkState(CheckState)
        /// The exposed value equals the supplied string. Secure input omits its value.
        case value(String)

        fileprivate func matches(_ element: ElementObservation) -> Bool {
            switch self {
            case .present: true
            case .enabled: element.isEnabled
            case .disabled: !element.isEnabled
            case .focused: element.isFocused
            case .readyForEditing: element.isReadyForEditing
            case .checkState(let state): element.checkState == state
            case .value(let value): element.value == value
            }
        }

        fileprivate var label: String {
            switch self {
            case .present: "present"
            case .enabled: "enabled"
            case .disabled: "disabled"
            case .focused: "focused"
            case .readyForEditing: "ready for editing"
            case .checkState(let state): state.rawValue
            case .value: "the requested value"
            }
        }
    }

    /// Waits across absence and state changes. Ambiguity, cancellation, a
    /// stale parent and isolation failures stop the wait immediately.
    public func wait(for state: State = .present, timeout: Duration = .seconds(1)) async throws -> Element {
        try await waitForMatch(timeout: timeout, condition: state.label, until: state.matches)
    }

    /// Waits for exactly one match satisfying a read-only predicate. Returns
    /// that handle without a second lookup. Its `atLookup` is the tested value.
    /// AppKit can change during a read. Actions still revalidate the handle.
    /// Absence and false retry. Ambiguity, stale scope, cancellation, loss of
    /// isolation and thrown errors stop the wait. Keep the predicate free of effects.
    public func waitUntil(
        timeout: Duration = .seconds(1), _ predicate: @MainActor (ElementObservation) throws -> Bool
    ) async throws -> Element {
        try await waitForMatch(timeout: timeout, condition: "a match for the predicate", until: predicate)
    }

    private func waitForMatch(
        timeout: Duration, condition: String, until predicate: @MainActor (ElementObservation) throws -> Bool
    ) async throws -> Element {
        var last = "absent"
        return try await host.poll(
            for: "\(lookup.description) to be \(condition), last observed \(last)", timeout: timeout
        ) {
            guard let match = try host.matches(lookup, count: .optional, retryAbsence: true).first else {
                last = "absent"
                return nil
            }
            guard try predicate(match.atLookup) else {
                last = match.atLookup.stateDescription
                return nil
            }
            return match
        }
    }

    /// Returns the exact table snapshot that satisfied the predicate. Read
    /// both AX and native state here. The predicate must be free of side effects.
    public func waitForTable(
        timeout: Duration = .seconds(1), until predicate: @MainActor (TableSnapshot) throws -> Bool
    ) async throws -> TableSnapshot {
        var last = "absent"
        return try await host.poll(for: "\(lookup.description), last observed \(last)", timeout: timeout) {
            guard let table = try host.matches(lookup, count: .optional, retryAbsence: true).first else {
                last = "absent"
                return nil
            }
            let snapshot = try table.tableSnapshot()
            last = snapshot.summary
            return try predicate(snapshot) ? snapshot : nil
        }
    }

    /// Waits for exactly this many matches. Zero can succeed on the first read.
    public func waitForCount(_ count: Int, timeout: Duration = .seconds(1)) async throws -> [Element] {
        guard count >= 0 else { throw AppKitTestError(.unsupported, "A match count cannot be negative.") }
        var observed = 0
        return try await host.poll(
            for: "\(count) matches for \(lookup.description), last observed \(observed)", timeout: timeout
        ) {
            let matches = try host.matches(lookup, count: .any, retryAbsence: count > 0)
            observed = matches.count
            return observed == count ? matches : nil
        }
    }

    /// Requires zero matches at every sample. Reads immediately, then about
    /// every 10 ms and once at or after the deadline. A zero interval reads once.
    /// Changes between reads can be missed, especially if the main actor stalls.
    /// An empty tree or an incomplete scope cannot establish absence.
    /// A single match or duplicates throw an unexpectedMatch error immediately.
    public func requireAbsence(for duration: Duration) async throws {
        if let failure = try await host.sample(for: duration, until: { try host.unexpectedMatch(lookup) }) {
            throw failure
        }
    }

    /// Checks sampled absence with a positive limit on gaps in observation.
    /// Sleeps for a quarter of the limit, clamped to 1–10 ms, or the remaining
    /// time if shorter. Measures from the start of each read to the end of
    /// the next, including both tree traversals. A single read counts too.
    ///
    /// A match, cancellation or an error reading the tree takes precedence.
    /// Otherwise an overrun throws `.unresponsive` at the end of the interval.
    /// Shorter changes between samples can still be missed. Record application
    /// events directly if every appearance matters.
    public func requireAbsence(for duration: Duration, maximumSampleGap: Duration) async throws {
        try Task.checkCancellation()
        let interval = try AppKitHost.samplingInterval(maximumGap: maximumSampleGap)
        var previousStart = ContinuousClock.now
        var longest = Duration.zero
        let failure = try await host.sample(for: duration, every: interval) {
            let start = ContinuousClock.now
            let match = try host.unexpectedMatch(lookup)
            // A node can be inspected anywhere within either traversal.
            longest = max(longest, ContinuousClock.now - previousStart)
            previousStart = start
            return match
        }
        if let failure { throw failure }
        guard longest <= maximumSampleGap else {
            throw AppKitTestError(
                .unresponsive,
                "Longest sampling interval for \(lookup.description) was \(longest), exceeding the limit of \(maximumSampleGap)."
            )
        }
    }

    /// Requires exactly one match now and waits for zero matches. A replacement
    /// with the same attributes still counts as present.
    public func waitForRemoval(timeout: Duration = .seconds(1)) async throws {
        try Task.checkCancellation()
        _ = try exactlyOne()
        let _: Void = try await host.poll(for: "\(lookup.description) to disappear", timeout: timeout) {
            try atMostOne() == nil ? () : nil
        }
    }

    /// Returns exactly one match. Both absence and ambiguity are errors.
    public func exactlyOne() throws -> Element { try host.matches(lookup, count: .one)[0] }

    /// Returns nil for absence and throws for ambiguity.
    public func atMostOne() throws -> Element? { try host.matches(lookup, count: .optional).first }

    /// Returns all matches in accessibility order. Throws if none are found.
    public func oneOrMore() throws -> [Element] { try host.matches(lookup, count: .some) }

    /// Returns zero or more matches in accessibility order.
    public func all() throws -> [Element] { try host.matches(lookup, count: .any) }

    /// Reads a fresh, immutable observation of exactly one match.
    public func read() throws -> ElementObservation { try exactlyOne().atLookup }
}

extension ElementObservation {
    fileprivate var stateDescription: String {
        var traits = [isEnabled ? "enabled" : "disabled"]
        if let checkState { traits.append(checkState.rawValue) }
        if let isEditable { traits.append(isEditable ? "editable" : "read-only") }
        traits.append(isFocused ? "focused" : "unfocused")
        return traits.joined(separator: ", ")
    }
}
