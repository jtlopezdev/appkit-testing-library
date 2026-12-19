// SPDX-FileCopyrightText: 2026 AppKitTesting contributors
// SPDX-License-Identifier: MPL-2.0

import AppKit

extension AppKitHost {
    /// Describes an exact, reusable query. The hierarchy is read only on resolution.
    /// Names use case-sensitive Swift String equality, including canonical equivalence.
    /// An explicit scope keeps its identity. Scoped timeout messages include
    /// the child and descendant filters used to select that scope.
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

    /// Waits for exactly one match. Pass a Boolean key path such as
    /// `until: \.isEnabled` or a read-only predicate to require more than presence.
    /// Absence and a false result retry. Ambiguity, a stale scope, cancellation,
    /// lost isolation and predicate errors stop the wait immediately.
    ///
    /// Returns the satisfying handle without another lookup. Its `atLookup`
    /// is the tested value. AppKit can change during a read, so actions still
    /// revalidate the handle. Keep the predicate free of side effects.
    public func wait(
        timeout: Duration = .seconds(1),
        until predicate: @MainActor (Element.Observation) throws -> Bool = { _ in true }
    ) async throws -> Element {
        var last = "absent"
        return try await host.poll(
            for: "\(lookup.description) to match, last observed \(last)", timeout: timeout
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
        timeout: Duration = .seconds(1), until predicate: @MainActor (Element.TableSnapshot) throws -> Bool
    ) async throws -> Element.TableSnapshot {
        var last = "absent"
        return try await host.poll(for: "\(lookup.description), last observed \(last)", timeout: timeout) {
            guard let table = try host.matches(lookup, count: .optional, retryAbsence: true).first else {
                last = "absent"
                return nil
            }
            let snapshot = try table.tableSnapshot
            last = snapshot.summary
            return try predicate(snapshot) ? snapshot : nil
        }
    }

    /// Returns observations from the first read with exactly this many matches.
    /// Other counts retry, including duplicates while waiting for one. Use
    /// `wait()` to act on a unique match and reject ambiguity immediately.
    /// Zero can succeed on the first read, even with no exposed nodes under
    /// an unhidden root. A hidden root cannot prove absence.
    @discardableResult
    public func wait(
        forCount count: Int, timeout: Duration = .seconds(1)
    ) async throws -> [Element.Observation] {
        guard count >= 0 else { throw AppKitTestError(.unsupported, "A match count cannot be negative.") }
        var observed = 0
        return try await host.poll(
            for: "\(count) matches for \(lookup.description), last observed \(observed)", timeout: timeout
        ) {
            let matches = try host.matches(lookup, count: .any, retryAbsence: count > 0)
            observed = matches.count
            return observed == count ? matches.map(\.atLookup) : nil
        }
    }

    /// Requires zero matches at every sample. Reads immediately, then about
    /// every 10 ms and once at or after the deadline. A zero interval reads once.
    /// Changes between reads can be missed, especially if the main actor stalls.
    /// Every sample, including a single zero-duration read, needs at least one
    /// exposed node in the host tree and a complete scope. An empty exposed
    /// group suffices. This guards against the entire UI disappearing during
    /// observation. For the last control use `waitForRemoval(timeout:after:)`.
    /// A single match or duplicates throw an unexpectedMatch error immediately.
    ///
    /// Set a positive `maximumSampleGap` to reject long gaps between observations.
    /// Sleeps for a quarter of the limit, clamped to 1–10 ms, or the remaining
    /// time if shorter. Measures from the start of each read to the end of
    /// the next, including both tree traversals. A single read counts too.
    ///
    /// A match, cancellation or an error reading the tree takes precedence.
    /// Otherwise an overrun throws `.unresponsive` at the end of the interval.
    /// Shorter changes between samples can still be missed. Record application
    /// events directly if every appearance matters.
    public func requireAbsence(for duration: Duration, maximumSampleGap: Duration? = nil) async throws {
        guard let maximumSampleGap else {
            if let failure = try await host.sample(for: duration, until: { try host.unexpectedMatch(lookup) })
            {
                throw failure
            }
            return
        }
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

    /// Resolves exactly one match, runs the action once, then waits for no
    /// matches. Synchronous removal succeeds. A replacement still counts as
    /// present. The last exposed node can disappear from an unhidden root.
    /// Ambiguity, a lost scope or a hidden host root ends the wait.
    ///
    /// The timeout applies after the action. Errors propagate without retrying
    /// the action. For a condition that may already hold use `wait(forCount: 0)`.
    public func waitForRemoval(
        timeout: Duration = .seconds(1), after action: @MainActor (Element) throws -> Void
    ) async throws {
        try Task.checkCancellation()
        guard timeout >= .zero else {
            throw AppKitTestError(.unsupported, "A removal timeout cannot be negative.")
        }
        let match = try exactlyOne()
        try Task.checkCancellation()
        try action(match)
        let _: Void = try await host.poll(for: "\(lookup.description) to disappear", timeout: timeout) {
            try atMostOne() == nil ? () : nil
        }
    }

    /// Returns exactly one match. Both absence and ambiguity are errors.
    public func exactlyOne() throws -> Element { try host.matches(lookup, count: .one)[0] }

    /// Returns nil for verified absence, including an unhidden root with no
    /// exposed nodes. Throws on ambiguity, a hidden host
    /// root or an unreadable scope.
    public func atMostOne() throws -> Element? { try host.matches(lookup, count: .optional).first }

    /// Returns all matches in accessibility order. Throws if none are found.
    public func oneOrMore() throws -> [Element] { try host.matches(lookup, count: .some) }

    /// Returns matches in accessibility order. A hidden host root or an
    /// incomplete search cannot establish an empty result.
    public func all() throws -> [Element] { try host.matches(lookup, count: .any) }

    /// Reads a fresh, immutable observation of exactly one match.
    public func read() throws -> Element.Observation { try exactlyOne().atLookup }
}

extension Element.Observation {
    fileprivate var stateDescription: String {
        var traits = [isEnabled ? "enabled" : "disabled"]
        if let reportedState { traits.append(reportedState.rawValue) }
        if let isEditable { traits.append(isEditable ? "editable" : "read-only") }
        traits.append(isFocused ? "focused" : "unfocused")
        return traits.joined(separator: ", ")
    }
}

extension AppKitHost {
    /// Captures exactly one button with this accessible name.
    public func button(_ name: String) throws -> Element {
        try byRole(.button, name: name).exactlyOne()
    }

    /// Captures exactly one static text element with this accessible name.
    public func staticText(_ name: String) throws -> Element {
        try byRole(.staticText, name: name).exactlyOne()
    }

    /// Captures exactly one text field with the search field subrole and this accessible name.
    public func searchField(_ name: String) throws -> Element {
        try byRole(.textField, name: name, subrole: .searchField).exactlyOne()
    }

    /// Captures exactly one text area with this accessible name, including read-only documents.
    public func textArea(_ name: String) throws -> Element {
        try byRole(.textArea, name: name).exactlyOne()
    }
}
