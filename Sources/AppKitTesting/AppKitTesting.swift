// SPDX-FileCopyrightText: 2026 AppKitTesting contributors
// SPDX-License-Identifier: MPL-2.0

import AppKit

/// A private test scope for one real AppKit content view.
///
/// Mount one fixture per test on the main actor. Use `defer { host.close() }`.
/// This never runs an application event loop or orders a window on screen.
@MainActor
public final class AppKitHost {
    private var mount: Mount?
    var recentActions: [StaticString] = []

    /// Arrow events always include the function flag. Set this to false
    /// to omit the numeric pad flag, as in the recorded XCUITest run.
    /// Applies to both pressKey and performKeyEquivalent.
    public var arrowKeysIncludeNumericPad = true

    /// Mounts a detached view on a canvas measured in points.
    public convenience init(_ view: NSView, size: NSSize = NSSize(width: 640, height: 480)) throws {
        try self.init(view: view, controller: nil, size: size)
    }

    /// Loads and mounts a controller as the hidden window's content view controller.
    public convenience init(_ controller: NSViewController, size: NSSize = NSSize(width: 640, height: 480))
        throws
    {
        _ = NSApplication.shared
        try self.init(view: controller.view, controller: controller, size: size)
    }

    private init(view: NSView, controller: NSViewController?, size: NSSize) throws {
        try Self.validate(size, style: .titled)
        guard view.window == nil, view.superview == nil else {
            throw AppKitTestError(
                .invalidHost, "The view is attached. Pass a detached root or use AppKitHost(window:).")
        }
        _ = NSApplication.shared
        let window = FixtureWindow(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: .titled, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        mount = Mount(window: window, root: view, owned: true)
        if let controller {
            window.contentViewController = controller
            window.setContentSize(size)
        } else {
            window.contentView = view
        }
        view.layoutSubtreeIfNeeded()
        // Loading a window with no initial responder can replace partial key
        // links with AppKit's geometric order. An unpresented window otherwise
        // skips that step. Preserve a caller's explicit initial responder.
        if window.initialFirstResponder == nil { window.recalculateKeyViewLoop() }
        try checkIsolation()
    }

    private static func validate(_ size: NSSize, style: NSWindow.StyleMask) throws {
        // AppKit documents a 10,000-point window-server limit. Check the
        // entire window frame before allocating backing or invoking callbacks.
        guard size.width > 0, size.height > 0, size.width <= 10_000, size.height <= 10_000 else {
            throw AppKitTestError(
                .invalidHost, "Provide a positive canvas size within AppKit's window limit.")
        }
        let frame = NSWindow.frameRect(forContentRect: NSRect(origin: .zero, size: size), styleMask: style)
        guard frame.width <= 10_000, frame.height <= 10_000 else {
            throw AppKitTestError(.invalidHost, "The canvas and window chrome exceed 10,000 points.")
        }
    }

    /// Resizes the existing window's content and runs layout. Preserves the
    /// component and its state. This also changes a borrowed window's size.
    /// Throws if AppKit or the fixture constrains the requested dimensions.
    public func resize(to size: NSSize) throws {
        remember("resize")
        let mount = try context()
        try Self.validate(size, style: mount.window.styleMask)
        mount.window.setContentSize(size)
        try checkIsolation()
        mount.root.layoutSubtreeIfNeeded()
        try checkIsolation()
        let actual = mount.root.frame.size
        guard actual == size else {
            throw AppKitTestError(.rejected, "Requested content size \(size), observed \(actual).")
        }
    }

    /// Borrows the content of a caller-owned hidden window. The caller retains
    /// responsibility for presentation, the lifetime of its controller, and cleanup.
    /// Use `defer: false` when constructing a window for keyboard or mouse
    /// events and NSButton tracking checks. Without a window number AppKit
    /// cannot associate an event with the receiving window.
    public init(window: NSWindow) throws {
        guard let root = window.contentView else {
            throw AppKitTestError(.invalidHost, "The borrowed window needs a content view.")
        }
        mount = Mount(window: window, root: root, owned: false)
        try checkIsolation()
    }

    /// Detaches the fixture and closes owned windows. Repeated calls have no effect.
    /// Asks an active text field in an owned window to abort editing before
    /// teardown. Commit explicitly and verify the effect before closing.
    /// The field and its cell's actions are suspended during cancellation and detachment.
    /// Continuous binding updates and earlier callbacks are not undone.
    /// Borrowed windows keep their editors.
    public func close() {
        guard let mount else { return }
        self.mount = nil
        guard mount.owned else { return }
        // Detaching can commit the editor. Even abortEditing can send the
        // restored text of an incremental search, independently of the
        // sendsActionOnEndEditing flag. Suspend the action before both steps.
        let field = mount.activeTextField
        let cell = field?.cell
        let action = field?.action
        let cellAction = cell?.action
        if action != nil { field?.action = nil }
        // A subclass can hide the cell's action or keep a separate one.
        if cell?.action != nil { cell?.action = nil }
        defer {
            if let field, field.cell === cell, field.action == nil, cell?.action == nil {
                if let action { field.action = action }
                if cell?.action != cellAction { cell?.action = cellAction }
            }
        }
        _ = field?.abortEditing()
        mount.window.contentViewController = nil
        mount.window.contentView = nil
        mount.window.close()
    }

    isolated deinit { close() }

    /// Verifies that this host is still attached, hidden, and neither key nor main.
    /// An attempted presentation on an owned window is a persistent failure.
    public func checkIsolation() throws {
        _ = try context()
    }

    // AppKit can call fixture code while reading permissions or resolving
    // a target. Check again at delivery, then check what the action did.
    func deliver<Result>(requiringMouseInput: Bool = false, _ action: () -> Result) throws -> Result {
        // Window policy can change during validation or between drag events.
        // A keyboard or accessibility action does not require a pointer route.
        if requiringMouseInput, try context().window.ignoresMouseEvents {
            throw AppKitTestError(.notHittable, "The hosted window ignores mouse events.")
        }
        try checkIsolation()
        let result = action()
        try checkIsolation()
        return result
    }

    // Closing the host detaches its root. Report the lifecycle failure
    // even when that same callback also invalidated a node's owner.
    func checkedObservation<T>(_ read: () throws -> T) throws -> T {
        let observation = Result(catching: read)
        try checkIsolation()
        return try observation.get()
    }

    struct Mount {
        let window: NSWindow
        let root: NSView
        let owned: Bool

        @MainActor var activeTextField: NSTextField? {
            guard let field = focusedField, field.window === window,
                let editor = field.currentEditor(), editor === window.firstResponder
            else { return nil }
            return field
        }
    }

    func context() throws -> Mount {
        guard let mount else { throw AppKitTestError(.closed, "This host has been closed.") }
        let window = mount.window
        guard !window.isVisible, !window.isKeyWindow, !window.isMainWindow,
            (window as? FixtureWindow)?.attemptedPresentation != true
        else {
            throw AppKitTestError(
                .isolation, "The fixture tried to present a window. Use a visible integration test.")
        }
        guard window.contentView === mount.root, mount.root.window === window else {
            throw AppKitTestError(.invalidHost, "The fixture's content view has been replaced or detached.")
        }
        return mount
    }

    func nodes() throws -> [Node] { try traversal().nodes }

    func traversal(checkingValueOf target: (any NSAccessibilityProtocol)? = nil) throws -> Node.Traversal {
        let root = try context().root
        root.layoutSubtreeIfNeeded()
        try checkIsolation()
        return try checkedObservation { try Node.tree(root, checkingValueOf: target) }
    }
}

private final class FixtureWindow: NSWindow {
    private(set) var attemptedPresentation = false

    override func order(_ place: NSWindow.OrderingMode, relativeTo otherWin: Int) {
        if place == .out {
            super.order(place, relativeTo: otherWin)
        } else {
            attemptedPresentation = true
        }
    }

    override func makeKeyAndOrderFront(_ sender: Any?) { attemptedPresentation = true }
    override func orderFrontRegardless() { attemptedPresentation = true }
    override func makeKey() { attemptedPresentation = true }
    override func makeMain() { attemptedPresentation = true }
}

/// A query or interaction failed. The reason is stable for programmatic checks.
public struct AppKitTestError: LocalizedError, CustomStringConvertible {
    /// A category for assertions. After an interaction fails, check for partial effects first.
    public enum Reason: String, CaseIterable, Sendable {
        /// The content, window or requested size is unsuitable for hosting.
        case invalidHost
        /// The host was closed or released. Retain it through the last assertion.
        case closed
        /// A window was presented or a target was outside the hosted content.
        case isolation
        /// A required element was absent from the query scope.
        case missing
        /// Several elements matched a singular query. Examine the candidates.
        case ambiguous
        /// This operation cannot be verified locally with the available controls or permissions.
        case unsupported
        /// The original identity, scope, binding or sampled state changed during validation.
        case stale
        /// The control was disabled or the editor was read-only.
        case disabled
        /// AppKit or a handler declined the request. It may already have had an effect.
        case rejected
        /// Input lacks the required focused view or the editor changed clients.
        case noFocus
        /// The requested state was not observed within the wait interval.
        case timedOut
        /// A required local hit or insertion position could not be confirmed.
        case notHittable
        /// A name audit found a control without an accessible name.
        case unlabeled
        /// A sampled absence check found at least one match.
        case unexpectedMatch
        /// A main-actor or accessibility sampling interval exceeded its specified limit.
        case unresponsive
    }

    /// The failure category to use in assertions.
    public let reason: Reason
    /// A diagnostic for the developer. Its wording can change.
    public let description: String
    /// Up to five matching or nearby controls from a failed query.
    public let candidates: [Candidate]
    /// The same diagnostic when this error is presented as a localized error.
    public var errorDescription: String? { description }

    init(_ reason: Reason, _ description: String, candidates: [Candidate] = []) {
        self.candidates = candidates
        self.reason = reason
        self.description = description
    }
}
