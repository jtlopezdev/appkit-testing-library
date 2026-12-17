// SPDX-FileCopyrightText: 2026 AppKitTesting contributors
// SPDX-License-Identifier: MPL-2.0

import AppKit

extension Element {
    /// Values from a single element lookup, independent of the host and native control.
    /// AppKit can change during a read. A matching observation cannot authorize an action.
    /// Editable text is available to the caller but omitted from the reflection summary.
    public struct Observation: Equatable, Sendable, CustomReflectable {
        /// The role exposed by AppKit, including for virtual accessibility children.
        public let role: NSAccessibility.Role
        /// A more specific kind, such as a search field or secure text field.
        public let subrole: NSAccessibility.Subrole?
        /// Accessible label, title, associated label, or static text content.
        /// Hidden, detached and foreign native captions cannot supply an
        /// associated label. Editable text never serves as a static text fallback.
        /// A button can expose a different title from its painted caption.
        public let name: String?
        /// The accessibility enabled flag, constrained by NSControl.isEnabled.
        /// Standard text views can be editable even when this is false.
        public let isEnabled: Bool
        /// Native editability for text fields and text views. Other elements return nil.
        public let isEditable: Bool?
        /// The native view or its field editor was the first responder at lookup.
        public let isFocused: Bool
        let reportedState: CheckState?
        /// The AX state for a checkbox, switch or radio button, when exposed.
        public var checkState: NSControl.StateValue? { reportedState?.native }
        /// The accessibility identifier at lookup, if supplied. It need not be unique.
        public let identifier: String?
        /// A string or number expressed as text. Secure or denied input returns nil.
        /// Text fields, buttons and sliders can report a value different from their
        /// cell or native state. Check the effect on the application separately.
        public let value: String?

        /// Eligibility only. This does not check focus. An editable text view
        /// or an enabled, editable text field qualifies. After calling `focus()`,
        /// check `try element.isFocused` to verify the current recipient.
        public var isEligibleForEditing: Bool {
            isEditable == true && (role == .textArea || isEnabled)
        }

        @MainActor
        init(_ node: Node) throws {
            role = node.role
            subrole = node.subrole
            name = node.name
            isEnabled = node.enabled
            isEditable = node.editable
            identifier = node.identifier
            isFocused = node.focused
            value = try node.readValue()
            reportedState = node.hasCheckState ? CheckState(value: value) : nil
        }

        /// Excludes text, labels and identifiers from incidental diagnostic output.
        public var customMirror: Mirror {
            Mirror(
                self,
                children: [
                    "role": role.rawValue, "isEnabled": isEnabled, "isEditable": isEditable as Any,
                    "isFocused": isFocused, "checkState": checkState as Any,
                ])
        }
    }
}
