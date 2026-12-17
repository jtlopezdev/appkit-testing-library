// SPDX-FileCopyrightText: 2026 AppKitTesting contributors
// SPDX-License-Identifier: MPL-2.0

import AppKit

extension Element {
    /// Activates a native button or switch through `performClick` or a virtual button
    /// through its accessibility action, exactly once. Always assert the outcome.
    /// Configured actions need an explicit target. Checks native click, press
    /// and adjustment forwarding. A control and its action cell must agree.
    /// Rejects changed bindings, the application and other windows.
    /// Give a virtual target a native parent or a hosted accessibility
    /// window. A nested virtual action needs a verifiable native parent.
    /// Checks virtual parent links and native cell containers around window reads.
    /// Rechecks permission and enabled state after inspecting the tree.
    /// With `requiringCenterHit`, check that the window accepts mouse events and
    /// that the content view accepts the midpoint. An `NSButton` cell must
    /// track the points described by `Element.Geometry.centerHit`,
    /// including the accessibility frame's center, applicable activation
    /// points and nearby points where an overlay may displace a click.
    /// The cell's tracking test needs an event for the hosted window.
    /// The view must still receive each original hit after tracking.
    /// A refusal can include a working click. No mouse event is dispatched.
    /// Use a visible test for tracking and routing.
    public func press(requiringCenterHit: Bool = false) throws {
        host?.remember("press")
        let (host, node) = try pressTarget()
        if let control = node.view as? NSControl,
            (control is NSButton && !(control is NSPopUpButton)) || control is NSSwitch,
            item === control || item === control.cell
        {
            try host.context().requireLocalTarget(control) {
                // Resolving the target can install an overlay or revoke Press.
                // The hit test and permission check can in turn change the tree.
                if requiringCenterHit { try requireCenterHit(of: node, in: host) }
                try node.requirePress()
                try revalidatePress()
            }
            try host.deliver(requiringMouseInput: requiringCenterHit) { control.performClick(nil) }
        } else if item is NSAccessibilityElement {
            guard !requiringCenterHit else {
                throw AppKitTestError(.unsupported, "A virtual button has no native center hit region.")
            }
            try deliverAccessibilityPress(in: host)
        } else {
            throw AppKitTestError(
                .unsupported,
                "Use performAccessibilityPress() for a custom NSView that implements an accessibility action."
            )
        }
    }

    /// Calls a custom NSView or virtual button's accessibility action once.
    /// A stepper, segment or pop-up button anywhere on a reported path to
    /// the action makes it read-only, even when the parent link is missing.
    /// A false result throws even if the action already changed the UI. There is
    /// no click fallback. Use press() for native NSButton controls.
    public func performAccessibilityPress() throws {
        host?.remember("performAccessibilityPress")
        let (host, _) = try pressTarget()
        guard item is NSAccessibilityElement || (item is NSView && !(item is NSControl)) else {
            throw AppKitTestError(
                .unsupported, "Accessibility presses require a custom NSView or virtual button.")
        }
        try deliverAccessibilityPress(in: host)
    }

    func pressTarget() throws -> (AppKitHost, Node) {
        let (host, node) = try activationTarget()
        try node.requirePress()
        return (host, node)
    }

    /// Check both snapshots. A virtual child can acquire or lose a read-only
    /// owner between discovery and activation.
    func activationTarget() throws -> (AppKitHost, Node) {
        try live(forActivation: true)
    }

    // Hit tests, selector permissions and target resolution all run fixture
    // code. Re-resolve the original identity and scope after those callbacks.
    func revalidateActivation(permitting selector: Selector? = nil) throws {
        let (_, current) = try activationTarget()
        // A sibling may withdraw one action without disabling the control.
        if let selector, !Node.permits(selector, on: item) {
            throw AppKitTestError(.unsupported, "The control no longer permits the requested action.")
        }
        try current.requireEnabled()
    }

    func revalidatePress() throws {
        try revalidateActivation(permitting: #selector(NSAccessibilityProtocol.accessibilityPerformPress))
    }

    private func deliverAccessibilityPress(in host: AppKitHost) throws {
        try revalidatePress()
        let accepted = try host.deliver { item.accessibilityPerformPress() }
        guard accepted else {
            throw AppKitTestError(.rejected, "The element rejected its accessibility press.")
        }
    }

    /// Makes this element the hosted window's first responder. Native text
    /// controls must be editable. Tables and outlines must be enabled. A
    /// custom text area receives keys directly, without a field editor.
    /// Checks the resulting responder or shared editor before returning.
    ///
    /// Set requiringCenterHit to reject a covered or clipped center. Moving
    /// focus can commit an edit or send an incremental search action. Keep
    /// those callbacks local. This never makes the window key or sends a click.
    public func focus(requiringCenterHit: Bool = false) throws {
        host?.remember("focus")
        let (host, node) = try activationTarget()
        let view = try node.focusTarget()
        let mount = try host.context()
        let responder = mount.window.firstResponder
        let field = mount.focusedField
        let commits = field?.cell?.sendsActionOnEndEditing == true
        let search = field as? NSSearchField
        let wholeSearch = search?.sendsWholeSearchString
        let canFocus = view.acceptsFirstResponder
        func validateDestination() throws {
            if requiringCenterHit { try requireCenterHit(of: activationTarget().1, in: host) }
            let (_, current) = try activationTarget()
            guard try current.focusTarget() === view else {
                throw AppKitTestError(.stale, "The focus destination changed during validation.")
            }
            guard mount.window.firstResponder === responder, mount.focusedField === field else {
                throw AppKitTestError(.noFocus, "Focus changed during responder validation.")
            }
            guard (field?.cell?.sendsActionOnEndEditing == true) == commits,
                search?.sendsWholeSearchString == wholeSearch
            else {
                throw AppKitTestError(.stale, "The end-edit action policy changed during validation.")
            }
        }
        // Even refocusing the same field can flush a pending incremental
        // search, independently of sendsActionOnEndEditing.
        if let field, commits || wholeSearch == false {
            try mount.requireLocalTarget(field, rechecking: validateDestination)
        } else {
            try validateDestination()
        }
        let accepted = try host.deliver(requiringMouseInput: requiringCenterHit) {
            canFocus && mount.window.makeFirstResponder(view)
        }
        guard accepted, try isFocused else {
            throw AppKitTestError(.rejected, "The control did not become the window's first responder.")
        }
    }

    /// Rechecks the original element and its current responder or field editor.
    /// Each read traverses the tree. Use atLookup.isFocused for the captured value.
    public var isFocused: Bool {
        get throws { try live().1.focused }
    }

    func live(forActivation: Bool = false) throws -> (AppKitHost, Node) {
        func visibleOnly() -> AppKitTestError {
            AppKitTestError(
                .unsupported,
                "Use a visible test to activate a segment, stepper or pop-up button. Segments and steppers can stop the test run loop."
            )
        }
        if forActivation && requiresVisibleActivation { throw visibleOnly() }
        guard let host else {
            throw AppKitTestError(
                .closed, "The host has been released. Retain it for the duration of the test.")
        }
        let tree = try host.traversal()
        if forActivation && tree.readOnly.contains(ObjectIdentifier(item)) { throw visibleOnly() }
        let node = try resolve(in: host, traversal: tree)
        return (host, node)
    }
}

extension Node {
    fileprivate func focusTarget() throws -> NSView {
        if let table = item as? NSTableView, role == .table || role == .outline {
            try requireEnabled()
            return table
        }
        // Native editors must pass the editability check even if a read-only
        // text view is willing to accept first responder.
        if role == .textArea, let custom = item as? NSView,
            !(custom is NSControl), !(custom is NSTextView)
        {
            return custom
        }
        guard role == .textField || role == .textArea else {
            throw AppKitTestError(.unsupported, "Focus requires a text field, text area, table or outline.")
        }
        return try editableView()
    }

    func editableView() throws -> NSView {
        guard let view, let editable else {
            throw AppKitTestError(
                .unsupported,
                "Editing requires an AppKit text field or text view."
            )
        }
        // A stock NSTextView can be editable while reporting AXEnabled false.
        if view is NSControl { try requireEnabled() }
        guard editable else { throw AppKitTestError(.disabled, "The text control is read-only.") }
        return view
    }

    func requirePress() throws {
        try requireEnabled()
        guard [.button, .checkBox, .radioButton].contains(role),
            Self.permits(#selector(NSAccessibilityProtocol.accessibilityPerformPress), on: item)
        else {
            throw AppKitTestError(
                .unsupported, "Press requires an accessible button, checkbox, radio button or switch.")
        }
    }
}
