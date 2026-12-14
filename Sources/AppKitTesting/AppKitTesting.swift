import AppKit

/// A private, unpresented window for testing a real AppKit view or view controller.
///
/// Create one per test on the main actor. Call `close()` in a defer block.
@MainActor
public final class AppKitHost {
    private let window: NSWindow
    private let root: NSView
    private var closed = false

    /// Mounts a detached view. The default canvas is 640 × 480 points.
    public init(_ view: NSView, size: NSSize = NSSize(width: 640, height: 480)) throws {
        guard view.window == nil, view.superview == nil else {
            throw AppKitTestError(.invalidHost, "The view is already attached. Pass a detached root.")
        }
        _ = NSApplication.shared
        window = NSWindow(contentRect: NSRect(origin: .zero, size: size),
                          styleMask: .titled, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        root = view
        window.contentView = view
        view.layoutSubtreeIfNeeded()
    }

    /// Detaches the fixture. Repeated calls have no effect.
    public func close() {
        guard !closed else { return }
        closed = true
        window.contentView = nil
        window.close()
    }

    isolated deinit { close() }

    func nodes() throws -> [Node] {
        guard !closed else { throw AppKitTestError(.closed, "This host has been closed.") }
        root.layoutSubtreeIfNeeded()
        return try Node.tree(root)
    }
}

/// A query or interaction failed. The reason is stable for programmatic checks.
public struct AppKitTestError: LocalizedError, CustomStringConvertible {
    public enum Reason: String, Sendable {
        case invalidHost, closed, missing, ambiguous, unsupported, stale
    }

    public let reason: Reason
    public let description: String
    public var errorDescription: String? { description }

    init(_ reason: Reason, _ description: String) {
        self.reason = reason
        self.description = description
    }
}
