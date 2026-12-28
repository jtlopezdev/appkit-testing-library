// SPDX-FileCopyrightText: 2026 AppKitTesting contributors
// SPDX-License-Identifier: MPL-2.0

import AppKit

extension Element {
    /// Start watching an already focused native recipient, optionally checking a
    /// document or session by object identity. Supply a side-effect-free read of
    /// the current object, which must exist when the watch starts. The initial
    /// identity is weak. Avoid retaining the document in the supplied closure.
    ///
    /// Owned windows also record responder changes through makeFirstResponder.
    /// Call sample() at borrowed window focus callbacks and at document changes
    /// to catch a departure and return between checks. Unobserved changes can
    /// escape detection. The watch never blocks a reply or moves focus.
    public func watchFocus(tracking document: (@MainActor () -> AnyObject?)? = nil) throws -> FocusWatch {
        try FocusWatch(self, document: document)
    }
}

/// A scoped check across callbacks. Keep it in the test and use weak captures
/// in the fixture. It retains the host and original input until released.
@MainActor
public final class FocusWatch: CustomReflectable {
    /// Omit the input and document from test failure reflection.
    public nonisolated var customMirror: Mirror { Mirror(self, children: [:], displayStyle: .class) }

    private let input: FocusedInput
    private let lifetime: CloseObserver
    private let document: (@MainActor () -> AnyObject?)?
    private weak var original: AnyObject?
    private var lostFocus = false
    private var changedDocument = false

    fileprivate init(_ element: Element, document: (@MainActor () -> AnyObject?)?) throws {
        input = try FocusedInput(element)
        lifetime = try input.host.observeClose()
        self.document = document
        original = document?()
        try verify()
    }

    /// Remember a different responder, field editor client or document even
    /// if it returns before verification. Read only local identities here.
    /// This is suitable for a fixture's own change notification.
    public func sample() {
        guard !lifetime.closed else { return }
        if !input.hasOriginalFocus { lostFocus = true }
        if let document {
            guard let original, document() === original else {
                changedDocument = true
                return
            }
            if !input.hasOriginalFocus { lostFocus = true }
        }
    }

    /// Verify the watch, perform one synchronous read, then verify again before
    /// returning its value. A failed initial check skips the read. A failed
    /// final check takes precedence over an error thrown by the read.
    ///
    /// Read a local value snapshot. This cannot prevent effects or retract
    /// an observation. A change of query, contents or revision can leave
    /// focus and document identity intact. Check those separately.
    public func read<Value>(_ observation: () throws -> Value) throws -> Value {
        try verify()
        let result = Result(catching: observation)
        try verify()
        return try result.get()
    }

    /// Recheck isolation, scope, native recipient and enabled state. Reports
    /// noFocus for an observed departure and stale for a changed document.
    /// A successful check leaves the watch running.
    public func verify() throws {
        guard !lifetime.closed else { throw CloseObserver.failure }
        try input.host.checkIsolation()
        do {
            try input.host.checkedObservation {
                try checkIdentity()
                try input.validate()
                try checkIdentity()
            }
            // The last isolation read can sample a departure and return.
            // Also recheck a change that persisted without an explicit sample.
            try checkRecordedChanges()
            try input.confirmRecipient()
            try checkIdentity()
        } catch let error as AppKitTestError where error.reason == .noFocus {
            // Validation can itself see the departure before sample runs.
            lostFocus = true
            throw error
        }
    }

    private func checkIdentity() throws {
        sample()
        try checkRecordedChanges()
    }

    private func checkRecordedChanges() throws {
        guard !lifetime.closed else { throw CloseObserver.failure }
        if lostFocus { throw AppKitTestError(.noFocus, "The original input lost focus during the watch.") }
        if changedDocument { throw AppKitTestError(.stale, "The tracked object changed during the watch.") }
    }
}
