// SPDX-FileCopyrightText: 2026 AppKitTesting contributors
// SPDX-License-Identifier: MPL-2.0

import AppKit

extension Element {
    /// Reads custom action names from the current accessibility element, which
    /// can be a control's cell. Preserves order and duplicates. Disabled controls
    /// may still advertise names. Rechecks permission and the original scope
    /// around the single read, which may run application code.
    /// This never invokes a handler or lists standard actions such as Press.
    /// Each access rechecks the live tree. Bind the result to reuse one reading.
    public var customActionNames: [String] {
        get throws {
            let (host, _) = try live()
            let selector = #selector(NSAccessibilityProtocol.accessibilityCustomActions)
            func requireAccess() throws {
                let allowed = Node.permits(selector, on: item)
                try host.checkIsolation()
                guard allowed else {
                    throw AppKitTestError(.unsupported, "This element denied access to its custom actions.")
                }
                _ = try live()
            }
            try requireAccess()
            let names = item.accessibilityCustomActions()?.map(\.name) ?? []
            try host.checkIsolation()
            try requireAccess()
            return names
        }
    }
}
