// SPDX-FileCopyrightText: 2026 AppKitTesting contributors
// SPDX-License-Identifier: MPL-2.0

import AppKit

/// A match with values captured at query time. Query again after an interaction.
/// Methods request actions. Each throwing property reads the live element,
/// rechecking the original scope, filters and object identity. Save the
/// returned value to make multiple assertions on the same observation.
/// Traversals and value reads can throw `.stale` when a getter hides a
/// native owner, moves it to a new parent or changes the native owner
/// of a cell or virtual element.
@MainActor
public final class Element: CustomReflectable {
    /// Immutable values captured when this handle was resolved. Use Locator.read()
    /// for a fresh observation, or isFocused to recheck this particular control.
    public nonisolated let atLookup: Observation

    /// Reflect only captured metadata, without the native object, host or text.
    public nonisolated var customMirror: Mirror {
        Mirror(self, children: ["atLookup": atLookup], displayStyle: .class)
    }

    weak var host: AppKitHost?
    let item: any NSAccessibilityProtocol
    let requiresVisibleActivation: Bool

    private let query: Query
    private let requiresUnique: Bool

    // A cell or virtual item may be reused by a different control with the
    // same name. Losing the weak reference must not turn it into an unowned item.
    private weak var originalOwner: NSView?
    private let hadOwner: Bool

    fileprivate var scopeDescription: String {
        let resolved = Pattern(
            role: atLookup.role, subrole: atLookup.subrole, name: atLookup.name,
            identifier: atLookup.identifier)
        return resolved.description + query.qualifiers
    }

    fileprivate init(
        host: AppKitHost, node: Node, query: Query, requiresUnique: Bool,
        traversal: Node.Traversal
    ) throws {
        self.query = query
        self.requiresUnique = requiresUnique
        self.host = host
        item = node.item
        requiresVisibleActivation = traversal.requiresVisibleActivation(node)
        originalOwner = node.nativeOwner
        hadOwner = node.nativeOwner != nil
        atLookup = try Observation(node)
    }

    func resolve(in host: AppKitHost, traversal: Node.Traversal) throws -> Node {
        let candidates = try query.selection(in: host, traversal: traversal).found
        guard self.host === host, let node = candidates.first(where: { $0.item === item }),
            node.nativeOwner === originalOwner, (node.nativeOwner != nil) == hadOwner,
            node.role == atLookup.role, node.subrole == atLookup.subrole, node.name == atLookup.name,
            node.identifier == atLookup.identifier
        else {
            throw AppKitTestError(
                .stale, "\(query.description) changed, moved, or belongs to another host. Query again.")
        }
        if requiresUnique && candidates.count > 1 {
            throw AppKitTestError(
                .ambiguous,
                "\(query.description) now has \(candidates.count) matches. Query again with a narrower scope."
            )
        }
        return node
    }
}

extension AppKitHost {
    /// Serializes the accessible hierarchy under the host's content view.
    /// A changed owner while reading check state can throw `.stale`.
    public func snapshot() throws -> [AccessibilitySnapshot] {
        try checkedObservation { try nodes().map { try $0.snapshot() } }
    }

    /// A readable outline of role, name, identifier and enabled state.
    public func debugTree() throws -> String {
        try checkedObservation { try nodes().descriptionTree() }
    }

    /// Rejects a hidden root, cycles, conflicting parents and known opaque
    /// children. A visible empty container can be complete.
    public func requireCompleteTree() throws {
        _ = try completeScope(within: nil)
    }

    /// Requires at least one match and a nonblank accessible name for every
    /// control of this role, including disabled controls. Always check the
    /// expected wording of important labels with an exact role query too.
    public func requireAccessibleNames(for role: NSAccessibility.Role, within scope: Element? = nil) throws {
        let (tree, roots) = try completeScope(within: scope)
        let found = roots.flattened.filter { $0.role == role }
        let query = Query(role, nil, nil, nil, scope)
        let unnamed = found.filter {
            $0.name?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty != false
        }
        guard found.isEmpty || !unnamed.isEmpty else { return }
        throw try checkedObservation {
            found.isEmpty
                ? try query.failure([], within: roots, tree: tree)
                : try query.unnamed(unnamed, tree: tree)
        }
    }

    func unexpectedMatch(_ query: Query) throws -> AppKitTestError? {
        let (tree, roots) = try completeScope(within: query.scope)
        guard !tree.nodes.isEmpty else {
            throw AppKitTestError(
                .unsupported,
                "Cannot sample absence of \(query.description) without an exposed accessibility node. "
                    + "Use waitForRemoval after initial presence or wait(forCount: 0) for a single empty result."
            )
        }
        let found = roots.flattened.filter(query.accepts)
        return found.isEmpty ? nil : try checkedObservation { try query.unexpected(found, tree: tree) }
    }

    private func completeScope(within scope: Element?) throws -> (tree: Node.Traversal, roots: [Node]) {
        let result = try traversal()
        try result.requireTree()
        let tree = result.nodes
        let parent = try scope?.resolve(in: self, traversal: result)
        try result.requireReadableRoot()
        try requireComplete(parent.map { [$0] } ?? tree)
        return (result, parent?.children ?? tree)
    }

    private func requireComplete(_ tree: [Node]) throws {
        if let partial = tree.flattened.first(where: { $0.omittedChildren > 0 }) {
            throw AppKitTestError(
                .unsupported,
                "The \(partial.role.rawValue) contains \(partial.omittedChildren) opaque children. Use an external accessibility test."
            )
        }
    }

    enum Count { case one, optional, some, any }

    func matches(_ query: Query, count: Count, retryAbsence: Bool = false) throws -> [Element] {
        let result = try traversal()
        let (roots, nodes, found) = try query.selection(in: self, traversal: result)
        if found.isEmpty, !retryAbsence, count == .any || count == .optional {
            try result.requireTree()
            try result.requireReadableRoot()
            if nodes.contains(where: { $0.omittedChildren > 0 }) {
                throw AppKitTestError(
                    .unsupported,
                    "Cannot establish absence of \(query.description) across opaque accessibility children. Narrow the scope, read tableSnapshot, or use an external accessibility query."
                )
            }
        }
        if (found.isEmpty && (count == .one || count == .some))
            || (found.count > 1 && (count == .optional || count == .one))
        {
            throw try checkedObservation { try query.failure(found, within: roots, tree: result) }
        }
        return try checkedObservation {
            try found.map {
                try Element(
                    host: self, node: $0, query: query, requiresUnique: count == .one || count == .optional,
                    traversal: result)
            }
        }
    }
}

@MainActor
struct Query {
    let pattern: Pattern
    let scope: Element?
    var children: [Pattern] = []
    var descendants: [Pattern] = []

    init(
        _ role: NSAccessibility.Role, _ name: String?, _ subrole: NSAccessibility.Subrole?,
        _ identifier: String?, _ scope: Element?
    ) {
        pattern = Pattern(role: role, subrole: subrole, name: name, identifier: identifier)
        self.scope = scope
    }

    var requiresTableChildren: Bool {
        ([pattern] + children + descendants).contains { [.row, .column, .cell].contains($0.role) }
    }

    // A retained element must meet the same scope checks as a fresh lookup.
    // Traversal visits an object only once. When two rows list it, the row
    // visited first cannot establish ownership for a structural query.
    func selection(in host: AppKitHost, traversal: Node.Traversal) throws
        -> (roots: [Node], nodes: [Node], found: [Node])
    {
        if scope != nil || !children.isEmpty || !descendants.isEmpty {
            try traversal.requireTree()
        }
        let parent = try scope?.resolve(in: host, traversal: traversal)
        if let parent, parent.omittedChildren > 0 {
            throw AppKitTestError(
                .unsupported,
                "The selected scope includes opaque children. Use tableSnapshot for tables or an external accessibility query."
            )
        }
        let roots = parent?.children ?? traversal.nodes
        let nodes = roots.flattened
        if requiresTableChildren,
            nodes.contains(where: { $0.view is NSTableView && $0.omittedChildren > 0 })
        {
            throw AppKitTestError(
                .unsupported,
                "AppKit exposes opaque table children. Use tableSnapshot for rows and selection.")
        }
        return (roots, nodes, nodes.filter(accepts))
    }

    func accepts(_ node: Node) -> Bool {
        guard pattern.accepts(node), children.allSatisfy({ node.children.contains(where: $0.accepts) })
        else { return false }
        guard !descendants.isEmpty else { return true }
        let children = node.children.flattened
        return descendants.allSatisfy { children.contains(where: $0.accepts) }
    }

    var description: String {
        pattern.description + qualifiers
    }

    fileprivate var qualifiers: String {
        var text = ""
        for child in children { text += " with child " + child.description }
        for child in descendants { text += " with descendant " + child.description }
        if let scope { text += " within " + scope.scopeDescription }
        return text
    }
}

@MainActor
struct Pattern {
    let role: NSAccessibility.Role
    let subrole: NSAccessibility.Subrole?
    let name: String?
    let identifier: String?

    var description: String {
        var text = role.rawValue
        if let subrole { text += " (" + subrole.rawValue + ")" }
        if let name { text += " named " + name.debugDescription }
        if let identifier { text += " id=" + identifier.debugDescription }
        return text
    }

    func accepts(_ node: Node) -> Bool {
        node.role == role && (name == nil || name == node.name)
            && (subrole == nil || subrole == node.subrole)
            && (identifier == nil || identifier == node.identifier)
    }
}

extension AppKitHost {
    /// Waits for an observable condition. The check should be free of side effects.
    /// An error thrown by the check ends the wait immediately.
    public func waitUntil(
        _ description: String, timeout: Duration = .seconds(1),
        _ check: @MainActor () throws -> Bool
    ) async throws {
        let _: Void = try await poll(for: description, timeout: timeout) {
            try check() ? () : nil
        }
    }

    func poll<T>(
        for description: @autoclosure () -> String, timeout: Duration, read: @MainActor () throws -> T?
    ) async throws -> T {
        if let result = try await sample(for: timeout, until: read) { return result }
        throw AppKitTestError(
            .timedOut,
            "Timed out after \(timeout) waiting for \(description()).\n\(try checkedObservation { try nodes().diagnosticTree() })"
        )
    }

    /// Stops at the first non-nil result. Otherwise a positive interval gets a
    /// separate final read, even when the first read consumed the interval.
    func sample<T>(
        for duration: Duration, every interval: Duration = .milliseconds(10),
        until read: @MainActor () throws -> T?
    ) async throws -> T? {
        guard duration >= .zero else {
            throw AppKitTestError(.unsupported, "An observation interval cannot be negative.")
        }
        let clock = ContinuousClock()
        let start = clock.now
        var final = duration == .zero
        while true {
            try Task.checkCancellation()
            try checkIsolation()
            let result = try read()
            try Task.checkCancellation()
            try checkIsolation()
            if result != nil || final { return result }
            let remaining = duration - (clock.now - start)
            if remaining > .zero {
                try await clock.sleep(for: min(interval, remaining))
            }
            final = clock.now - start >= duration
        }
    }
}
