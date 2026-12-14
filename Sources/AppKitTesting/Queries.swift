// SPDX-FileCopyrightText: 2026 AppKitTesting contributors
// SPDX-License-Identifier: MPL-2.0

import AppKit

/// A match with values captured at query time. Query again after an interaction.
/// Live operations recheck the original scope, filters and object identity.
/// Traversals and value reads can throw `.stale` when a getter hides a
/// native owner, moves it to a new parent or changes the native owner
/// of a cell or virtual element.
@MainActor
public final class Element {
    /// The role exposed by AppKit, including for virtual accessibility children.
    public let role: NSAccessibility.Role
    /// A more specific kind, such as a search field or secure text field.
    public let subrole: NSAccessibility.Subrole?
    /// Accessible label, title, associated label, or static text content.
    /// Hidden, detached and foreign native captions cannot supply an
    /// associated label. Editable text never serves as a static text fallback.
    /// A button can expose a different title from its painted caption.
    public let name: String?
    /// The accessibility enabled flag, constrained by NSControl.isEnabled.
    /// Standard text views can be editable even when this is false.
    public let isEnabled: Bool
    /// Native editability for text fields and text views. Other elements return nil.
    public let isEditable: Bool?
    /// The native view or its field editor was the first responder at lookup.
    public let isFocused: Bool
    /// The AX state for a checkbox, switch or radio button, when exposed.
    public let checkState: CheckState?
    /// The accessibility identifier at lookup, if supplied. It need not be unique.
    public let identifier: String?
    /// A string or number expressed as text. Secure or denied input returns nil.
    /// Text fields, buttons and sliders can report a value different from their
    /// cell or native state. Check the effect on the application separately.
    public let value: String?

    weak var host: AppKitHost?
    let item: any NSAccessibilityProtocol
    let requiresVisibleActivation: Bool

    private let query: Query
    private let requiresUnique: Bool
    // A cell or virtual item may be reused by a different control with the
    // same name. Losing the weak reference must not turn it into an unowned item.
    private weak var originalOwner: NSView?
    private let hadOwner: Bool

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
        role = node.role
        subrole = node.subrole
        name = node.name
        isEnabled = node.enabled
        isEditable = node.editable
        identifier = node.identifier
        isFocused = node.focused
        value = try node.readValue()
        checkState = node.hasCheckState ? CheckState(value: value) : nil
    }

    func resolve(in host: AppKitHost, traversal: Node.Traversal) throws -> Node {
        let candidates = try query.selection(in: host, traversal: traversal).found
        guard self.host === host, let node = candidates.first(where: { $0.item === item }),
            node.nativeOwner === originalOwner, (node.nativeOwner != nil) == hadOwner,
            node.role == role, node.subrole == subrole, node.name == name,
            node.identifier == identifier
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
    /// Returns exactly one match. All filters are exact and cumulative.
    public func getByRole(
        _ role: NSAccessibility.Role, name: String? = nil, subrole: NSAccessibility.Subrole? = nil,
        identifier: String? = nil,
        within scope: Element? = nil
    ) throws -> Element {
        let query = Query(role, name, subrole, identifier, scope)
        return try matches(query, count: .one)[0]
    }

    /// Returns nil for no match. Multiple matches always throw.
    public func queryByRole(
        _ role: NSAccessibility.Role, name: String? = nil, subrole: NSAccessibility.Subrole? = nil,
        identifier: String? = nil,
        within scope: Element? = nil
    ) throws -> Element? {
        try matches(Query(role, name, subrole, identifier, scope), count: .optional).first
    }

    /// Returns one or more matches in accessibility tree order. Throws if absent.
    public func getAllByRole(
        _ role: NSAccessibility.Role, name: String? = nil, subrole: NSAccessibility.Subrole? = nil,
        identifier: String? = nil,
        within scope: Element? = nil
    ) throws -> [Element] {
        try matches(Query(role, name, subrole, identifier, scope), count: .some)
    }

    /// Returns all matches in accessibility tree order, including an empty array.
    public func queryAllByRole(
        _ role: NSAccessibility.Role, name: String? = nil, subrole: NSAccessibility.Subrole? = nil,
        identifier: String? = nil,
        within scope: Element? = nil
    ) throws -> [Element] {
        try matches(Query(role, name, subrole, identifier, scope), count: .any)
    }

    /// Serializes the accessible hierarchy under the host's content view.
    /// A changed owner while reading check state can throw `.stale`.
    public func snapshot() throws -> [AccessibilitySnapshot] {
        try checkedObservation { try nodes().map { try $0.snapshot() } }
    }

    /// A readable outline of role, name, identifier and enabled state.
    public func debugTree() throws -> String {
        try checkedObservation { try nodes().descriptionTree() }
    }

    /// Fails on cycles, conflicting parents or known opaque children. Use before
    /// asserting completeness for a tree that may include search or table proxies.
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
        guard !tree.isEmpty else {
            throw AppKitTestError(
                .unsupported,
                "Cannot establish absence of \(query.description) in an empty accessibility tree.")
        }
        let found = roots.flattened.filter(query.accepts)
        return found.isEmpty ? nil : try checkedObservation { try query.unexpected(found, tree: tree) }
    }

    private func completeScope(within scope: Element?) throws -> (tree: [Node], roots: [Node]) {
        let result = try traversal()
        try result.requireTree()
        let tree = result.nodes
        let parent = try scope?.resolve(in: self, traversal: result)
        try requireComplete(parent.map { [$0] } ?? tree)
        return (tree, parent?.children ?? tree)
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
        let tree = result.nodes
        let (roots, nodes, found) = try query.selection(in: self, traversal: result)
        if found.isEmpty, !retryAbsence, count == .any || count == .optional {
            try result.requireTree()
            if nodes.contains(where: { $0.omittedChildren > 0 }) {
                throw AppKitTestError(
                    .unsupported,
                    "Cannot establish absence of \(query.description) across opaque accessibility children. Narrow the scope, read tableSnapshot(), or use an external accessibility query."
                )
            }
        }
        if (found.isEmpty && (count == .one || count == .some))
            || (found.count > 1 && (count == .optional || count == .one))
        {
            throw try checkedObservation { try query.failure(found, within: roots, tree: tree) }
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
                "The selected scope includes opaque children. Use tableSnapshot() for tables or an external accessibility query."
            )
        }
        let roots = parent?.children ?? traversal.nodes
        let nodes = roots.flattened
        if requiresTableChildren,
            nodes.contains(where: { $0.view is NSTableView && $0.omittedChildren > 0 })
        {
            throw AppKitTestError(
                .unsupported,
                "AppKit exposes opaque table children. Use tableSnapshot() for rows and selection.")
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
        var text = pattern.description
        for child in children { text += " with child " + child.description }
        for child in descendants { text += " with descendant " + child.description }
        if let scope {
            text += " within " + scope.role.rawValue
            if let name = scope.name { text += " " + name.debugDescription }
            if let identifier = scope.identifier { text += " id=" + identifier.debugDescription }
        }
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
    /// Waits cooperatively for one match. Ambiguity and stale scopes fail immediately.
    public func findByRole(
        _ role: NSAccessibility.Role, name: String? = nil, subrole: NSAccessibility.Subrole? = nil,
        identifier: String? = nil,
        within scope: Element? = nil, timeout: Duration = .seconds(1)
    ) async throws -> Element {
        try await byRole(role, name: name, subrole: subrole, identifier: identifier, within: scope)
            .wait(timeout: timeout)
    }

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
