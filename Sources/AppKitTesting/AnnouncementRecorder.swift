// SPDX-FileCopyrightText: 2026 AppKitTesting contributors
// SPDX-License-Identifier: MPL-2.0

import AppKit

/// A fixture-local replacement for a window announcement callback. Pass
/// `recorder.record` as the callback. Never posts to accessibility services.
/// Does not intercept NSAccessibility.post or establish what VoiceOver spoke.
@MainActor
public final class AnnouncementRecorder: CustomReflectable {
    private struct Request {
        weak var window: NSWindow?
        let message: String
    }
    private var requests: [Request] = []

    public init() {}

    public nonisolated var customMirror: Mirror { Mirror(self, children: [:]) }

    /// Records each request, including duplicates, in delivery order.
    public func record(_ window: NSWindow, _ message: String) {
        requests.append(Request(window: window, message: message))
    }

    /// Returns the messages for this host's window. Use a fresh recorder per
    /// fixture. The returned strings may include sensitive information.
    public func messages(in host: AppKitHost) throws -> [String] {
        let window = try host.context().window
        return requests.compactMap { $0.window === window ? $0.message : nil }
    }
}
