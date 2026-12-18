// SPDX-FileCopyrightText: 2026 AppKitTesting contributors
// SPDX-License-Identifier: MPL-2.0

import AppKit

/// A fixture-local replacement for a window announcement callback. Pass
/// `recorder.record` as the callback or `recorder.recordWithPriority` for
/// a callback supplying an AppKit priority. Never posts to accessibility services.
/// Does not intercept NSAccessibility.post or establish what VoiceOver spoke.
@MainActor
public final class AnnouncementRecorder: CustomReflectable {
    /// A snapshot of one request without a reference to its destination.
    public struct Request: Equatable, Sendable, CustomReflectable {
        /// The original message. Explicit assertions on this text can expose it.
        public let message: String
        /// The supplied priority, or nil when the callback omitted it.
        public let priority: NSAccessibilityPriorityLevel?

        /// Keep message text out of incidental reflection.
        public var customMirror: Mirror { Mirror(self, children: ["priority": priority as Any]) }
    }

    /// Requests observed through one recorder at the time of the read.
    /// No destination window is retained.
    public struct Snapshot: Equatable, Sendable {
        /// All requests to any destination, including duplicates.
        public let totalCount: Int
        /// Requests to the specified window in callback order.
        public let requests: [Request]
        /// Requests to other windows, including destinations since released.
        public var otherCount: Int { totalCount - requests.count }
    }

    private struct Entry {
        weak var window: NSWindow?
        let request: Request
    }
    private var entries: [Entry] = []

    /// Creates an empty recorder. Use one per fixture and share it between
    /// the windows whose requests should contribute to the same total.
    public init() {}

    public nonisolated var customMirror: Mirror { Mirror(self, children: [:]) }

    /// All requests, including duplicates and those sent to other or released windows.
    /// Compare with the expected message count as well as checking ``messages(in:)``.
    public var requestCount: Int { entries.count }

    /// Records each request in callback order without inferring a priority.
    public func record(_ window: NSWindow, _ message: String) {
        entries.append(Entry(window: window, request: Request(message: message, priority: nil)))
    }

    /// Records the priority provided at the fixture's announcement boundary.
    public func recordWithPriority(
        _ window: NSWindow, _ message: String, _ priority: NSAccessibilityPriorityLevel
    ) {
        entries.append(Entry(window: window, request: Request(message: message, priority: priority)))
    }

    /// Filters by identity without inspecting or changing the window. Works
    /// before dismissal and after cleanup while the caller retains the window.
    /// Check both the expected requests and zero other requests to catch extras.
    /// This checks neither host isolation nor delivery to VoiceOver.
    public func snapshot(for window: NSWindow) -> Snapshot {
        Snapshot(
            totalCount: entries.count,
            requests: entries.compactMap { $0.window === window ? $0.request : nil })
    }

    /// Validates host isolation and returns only requests for this host's window, in callback order.
    public func requests(in host: AppKitHost) throws -> [Request] {
        snapshot(for: try host.context().window).requests
    }

    /// Returns the messages for this host's window. Use a fresh recorder per
    /// fixture. The returned strings may include sensitive information.
    public func messages(in host: AppKitHost) throws -> [String] {
        try requests(in: host).map(\.message)
    }
}
