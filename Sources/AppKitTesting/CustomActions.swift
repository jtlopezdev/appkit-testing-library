// SPDX-FileCopyrightText: 2026 AppKitTesting contributors
// SPDX-License-Identifier: MPL-2.0

import AppKit

extension Element {
    /// Reads custom action names from the current accessibility element, which
    /// can be a control's cell. Preserves order and duplicates. Disabled controls
    /// may still advertise names. Throws if the element denies inspection.
    /// This never invokes a handler or lists standard actions such as Press.
    public func customActionNames() throws -> [String] {
        let (host, _) = try live()
        let selector = #selector(NSAccessibilityProtocol.accessibilityCustomActions)
        let allowed = Node.permits(selector, on: item)
        try host.checkIsolation()
        guard allowed else {
            throw AppKitTestError(.unsupported, "This element denied access to its custom actions.")
        }
        let names = item.accessibilityCustomActions()?.map(\.name) ?? []
        try host.checkIsolation()
        return names
    }
}
