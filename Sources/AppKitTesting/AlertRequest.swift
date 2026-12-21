// SPDX-FileCopyrightText: 2026 AppKitTesting contributors
// SPDX-License-Identifier: MPL-2.0

import AppKit

extension PreparedWindow {
    /// Use at a fixture's presentation boundary instead of presenting the alert.
    /// The caller supplies its own Escape mapping. No keyboard event or sheet is created.
    public func captureAlert(
        _ alert: NSAlert, for owner: NSWindow, escapeResponse: NSApplication.ModalResponse,
        completion: @escaping @MainActor (NSApplication.ModalResponse) -> Void
    ) throws -> AlertRequest {
        let pending = PendingAlertResponse(completion)
        pending.observe(window)
        return try checked {
            guard owner === window else {
                throw AppKitTestError(.invalidHost, "The alert belongs to another owner.")
            }
            let alertWindow = alert.window
            pending.observe(alertWindow)
            guard owner !== alertWindow, owner.attachedSheet == nil, alertWindow.sheetParent == nil
            else {
                throw AppKitTestError(.invalidHost, "Expected this hidden owner and an unattached alert.")
            }
            let panel = try PreparedWindow(alertWindow)
            do {
                alert.layout()
                let request = try AlertRequest(
                    owner: self, panel: panel, alert: alert,
                    escapeResponse: escapeResponse, pending: pending)
                try request.validate()
                return request
            } catch {
                panel.host.close()
                throw error
            }
        }
    }

    /// Snapshot and one-shot completion for a fixture-owned alert. Keep callbacks
    /// local. Check the model or UI after responding. Test actual dismissal separately.
    @MainActor
    public final class AlertRequest {
        public let message: String
        public let informativeText: String
        public let buttons: [Button]
        public let escapeResponse: NSApplication.ModalResponse
        private let owner: PreparedWindow
        private let panel: PreparedWindow
        private let alert: NSAlert
        private let controls: [NSButton]
        private let pending: PendingAlertResponse

        fileprivate init(
            owner: PreparedWindow, panel: PreparedWindow, alert: NSAlert,
            escapeResponse: NSApplication.ModalResponse,
            pending: PendingAlertResponse
        ) throws {
            self.owner = owner
            self.panel = panel
            self.alert = alert
            self.escapeResponse = escapeResponse
            self.pending = pending
            message = alert.messageText
            informativeText = alert.informativeText
            controls = alert.buttons
            buttons = try panel.buttons(in: alert)
        }

        isolated deinit { panel.host.close() }

        fileprivate func validate() throws {
            try owner.host.checkIsolation()
            // Either the button or message getters can invalidate the other snapshot.
            try validateButtons()
            guard alert.messageText == message, alert.informativeText == informativeText,
                alert.window === panel.window, panel.window.sheetParent == nil,
                owner.window.attachedSheet == nil, !pending.closed
            else { throw AppKitTestError(.stale, "The alert request changed before the response.") }
            try validateButtons()
            try owner.host.checkIsolation()
            guard !pending.closed else {
                throw AppKitTestError(.stale, "A window closed while validating the alert.")
            }
        }

        private func validateButtons() throws {
            guard try panel.buttons(in: alert) == buttons,
                alert.buttons.elementsEqual(controls, by: { $0 === $1 })
            else { throw AppKitTestError(.stale, "The alert buttons changed before the response.") }
            try panel.host.checkIsolation()
        }

        /// Deliver the modal response for an enabled, zero-based button index.
        /// One attempt consumes the request, even if validation or a post-check fails.
        public func respond(at index: Int) throws {
            let completion = try pending.take()
            defer { panel.host.close() }
            guard buttons.indices.contains(index), buttons[index].enabled else {
                throw AppKitTestError(.rejected, "Choose an enabled button in the captured alert.")
            }
            try validate()
            let response = NSApplication.ModalResponse(
                rawValue: NSApplication.ModalResponse.alertFirstButtonReturn.rawValue + index)
            try owner.host.deliver {
                if !pending.closed { completion(response) }
            }
            try panel.host.checkIsolation()
            guard !pending.closed else {
                throw AppKitTestError(.stale, "A window closed while the alert response was being delivered.")
            }
        }
    }
}

// Start observing before layout or metadata reads. Closing a borrowed window
// can leave its content and window number intact, even during capture.
@MainActor
private final class PendingAlertResponse {
    private(set) var closed = false
    private var completion: (@MainActor (NSApplication.ModalResponse) -> Void)?

    init(_ completion: @escaping @MainActor (NSApplication.ModalResponse) -> Void) {
        self.completion = completion
    }

    func observe(_ window: NSWindow) {
        NotificationCenter.default.addObserver(
            self, selector: #selector(windowClosed), name: NSWindow.willCloseNotification, object: window)
    }

    @objc private func windowClosed(_ notification: Notification) {
        closed = true
        completion = nil
    }

    isolated deinit { NotificationCenter.default.removeObserver(self) }

    // Consume before reading button configuration, which can reenter respond(at:).
    func take() throws -> @MainActor (NSApplication.ModalResponse) -> Void {
        guard let completion else {
            throw AppKitTestError(.stale, "The alert request expired or was already answered.")
        }
        self.completion = nil
        return completion
    }
}
