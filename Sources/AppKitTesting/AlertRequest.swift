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
        try checked {
            guard owner === window, owner !== alert.window,
                owner.attachedSheet == nil, alert.window.sheetParent == nil
            else {
                throw AppKitTestError(.invalidHost, "Expected this hidden owner and an unattached alert.")
            }
            let panel = try PreparedWindow(alert.window)
            do {
                alert.layout()
                let request = try AlertRequest(
                    owner: self, panel: panel, alert: alert,
                    escapeResponse: escapeResponse, completion: completion)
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
        private var closed = false
        private var completion: (@MainActor (NSApplication.ModalResponse) -> Void)?

        fileprivate init(
            owner: PreparedWindow, panel: PreparedWindow, alert: NSAlert,
            escapeResponse: NSApplication.ModalResponse,
            completion: @escaping @MainActor (NSApplication.ModalResponse) -> Void
        ) throws {
            self.owner = owner
            self.panel = panel
            self.alert = alert
            self.escapeResponse = escapeResponse
            self.completion = completion
            message = alert.messageText
            informativeText = alert.informativeText
            controls = alert.buttons
            buttons = try panel.buttons(in: alert)
            // Closing a borrowed window can leave its content and window number intact.
            for window in [owner.window, panel.window] {
                NotificationCenter.default.addObserver(
                    self, selector: #selector(windowClosed), name: NSWindow.willCloseNotification,
                    object: window)
            }
        }

        @objc private func windowClosed(_ notification: Notification) {
            closed = true
            completion = nil
        }

        isolated deinit {
            NotificationCenter.default.removeObserver(self)
            panel.host.close()
        }

        fileprivate func validate() throws {
            try owner.host.checkIsolation()
            guard try panel.buttons(in: alert) == buttons,
                alert.buttons.elementsEqual(controls, by: { $0 === $1 }),
                alert.messageText == message, alert.informativeText == informativeText,
                alert.window === panel.window, panel.window.sheetParent == nil,
                owner.window.attachedSheet == nil, !closed
            else { throw AppKitTestError(.stale, "The alert request changed before the response.") }
            try panel.host.checkIsolation()
            try owner.host.checkIsolation()
        }

        /// Deliver the modal response for an enabled, zero-based button index.
        /// One attempt consumes the request, even if validation or a post-check fails.
        public func respond(at index: Int) throws {
            guard let completion else {
                throw AppKitTestError(.stale, "This alert request has already been answered.")
            }
            // Even reading button configuration can reenter this method.
            self.completion = nil
            defer { panel.host.close() }
            guard buttons.indices.contains(index), buttons[index].enabled else {
                throw AppKitTestError(.rejected, "Choose an enabled button in the captured alert.")
            }
            try validate()
            let response = NSApplication.ModalResponse(
                rawValue: NSApplication.ModalResponse.alertFirstButtonReturn.rawValue + index)
            try owner.host.deliver { completion(response) }
            try panel.host.checkIsolation()
            guard !closed else {
                throw AppKitTestError(.stale, "A window closed while the alert response was being delivered.")
            }
        }
    }
}
