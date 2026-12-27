// SPDX-FileCopyrightText: 2026 AppKitTesting contributors
// SPDX-License-Identifier: MPL-2.0

import AppKit

/// Hold the one-shot completions of a fixture-local dependency and answer them
/// in test order. Inject capture at the real request boundary. Use value types
/// for request snapshots and keep each callback local to the hidden fixture.
///
/// Respond even when the user has moved on. The component decides whether to
/// accept the result. Check the model, focus and UI after each delivery. A
/// callback that schedules work needs its own observable completion signal.
@MainActor
public final class ReplyQueue<Request, Response>: CustomReflectable {
    /// Requests in capture order, including those already answered.
    /// Retains each supplied value without copying reference objects.
    public private(set) var requests: [Request] = []

    /// Indices whose callbacks are still available, in capture order.
    public var pendingIndices: [Int] { replies.keys.sorted() }

    /// Indices in callback entry order, including nested or failed deliveries.
    /// Excludes attempts that failed validation before entering the callback.
    public private(set) var deliveryOrder: [Int] = []

    /// Indices of callbacks executing synchronously, from outermost to innermost.
    /// A callback stays active while it delivers a nested reply, even if the host closes.
    public private(set) var activeIndices: [Int] = []

    /// Indices in synchronous callback return order, recorded before postflight
    /// isolation checks. A return says nothing about work the callback scheduled.
    public private(set) var returnOrder: [Int] = []

    /// Omit the requests, callbacks and host from test failure reflection.
    public nonisolated var customMirror: Mirror { Mirror(self, children: [:], displayStyle: .class) }

    private weak var host: AppKitHost?
    private let lifetime: CloseObserver
    private var replies: [Int: @MainActor (Response) -> Void] = [:]

    /// Bind to one host. Closing the host or window releases unanswered callbacks
    /// without invoking them. Do not store continuations that require a reply.
    public init(in host: AppKitHost) throws {
        self.host = host
        lifetime = try host.observeClose()
        lifetime.onClose = { [weak self] in self?.replies.removeAll() }
    }

    /// Capture a request without running the completion. Equal requests receive
    /// distinct zero-based indices. Captures after teardown are ignored.
    public func capture(_ request: Request, reply: @escaping @MainActor (Response) -> Void) {
        guard !lifetime.closed, host != nil else { return }
        replies[requests.count] = reply
        requests.append(request)
    }

    /// Consume one pending index before checking isolation, then call back once
    /// on the main actor. A repeated or unknown index throws stale. A failure
    /// after delivery can leave effects in the fixture. Never retry a reply.
    public func respond(to index: Int, with response: Response) throws {
        guard let host, !lifetime.closed else { throw CloseObserver.failure }
        guard let reply = replies.removeValue(forKey: index) else {
            throw AppKitTestError(.stale, "No pending reply for request \(index).")
        }
        try host.deliver {
            guard !lifetime.closed else { return }
            deliveryOrder.append(index)
            activeIndices.append(index)
            defer {
                activeIndices.removeLast()
                returnOrder.append(index)
            }
            reply(response)
        }
        guard !lifetime.closed else { throw CloseObserver.failure }
    }
}

// A borrowed window can close without detaching its content. Also expire
// when the host closes without touching the borrowed window.
@MainActor
final class CloseObserver: NSObject {
    private(set) var closed = false
    var onClose: (() -> Void)?
    static var failure: AppKitTestError { AppKitTestError(.closed, "The host or its window closed.") }

    init(_ window: NSWindow) {
        super.init()
        NotificationCenter.default.addObserver(
            self, selector: #selector(windowClosed), name: NSWindow.willCloseNotification, object: window)
    }

    @objc private func windowClosed(_ notification: Notification) { expire() }

    func expire() {
        guard !closed else { return }
        closed = true
        onClose?()
        onClose = nil
    }

    isolated deinit { NotificationCenter.default.removeObserver(self) }
}
