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
    /// track the points described by `ElementGeometry.isCenterHittable`,
    /// including the accessibility frame's center, applicable activation
    /// points and nearby points where an overlay may displace a click.
    /// The cell's tracking test needs an event for the hosted window.
    /// The view must still receive each original hit after tracking.
    /// A refusal can include a working click. No mouse event is dispatched.
    /// Use a visible test for tracking and routing.
    public func press(requiringCenterHit: Bool = false) throws {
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

    /// Asks this window to make a text field or text view its first responder.
    /// Set requiringCenterHit to reject a covered or clipped center before focusing.
    /// Rechecks the destination and any pending end-edit or incremental
    /// search action before changing focus. An earlier edit can already have
    /// queued work in AppKit. Keep the target local until that work finishes.
    /// This does not make the window key or synthesize a pointer click.
    public func focusForEditing(requiringCenterHit: Bool = false) throws {
        let (host, node) = try live()
        let view = try node.editableView()
        try makeFirstResponder(view, in: host, requiresEditing: true, requiringCenterHit: requiringCenterHit)
    }

    /// Requests keyboard focus for a native table or outline, or for a custom
    /// NSView with the text-area role. Leaves row selection to AppKit.
    /// Plain NSView can report AXEnabled false even when it accepts keys. AppKit
    /// decides responder eligibility here. Verify the effect of subsequent input.
    /// For editable NSTextField and NSTextView controls use focusForEditing().
    public func requestFirstResponder() throws {
        let (host, node) = try activationTarget()
        if let table = item as? NSTableView, atLookup.role == .table || atLookup.role == .outline {
            try node.requireEnabled()
            try makeFirstResponder(table, in: host, requiresEditing: false)
            return
        }
        guard atLookup.role == .textArea, let view = item as? NSView,
            !(view is NSControl), !(view is NSTextView)
        else {
            throw AppKitTestError(
                .unsupported,
                "Request a table, outline or custom text area. Use focusForEditing() for a text control.")
        }
        try makeFirstResponder(view, in: host, requiresEditing: false)
    }

    private func makeFirstResponder(
        _ view: NSView, in host: AppKitHost, requiresEditing: Bool, requiringCenterHit: Bool = false
    ) throws {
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
            if requiresEditing { _ = try current.editableView() }
            if view is NSTableView { try current.requireEnabled() }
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
        guard accepted, try hasFocusNow() else {
            throw AppKitTestError(.rejected, "The control did not become the window's first responder.")
        }
    }

    /// Checks actual responder identity, including a text field's shared editor.
    public func hasFocusNow() throws -> Bool {
        try live().1.focused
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
    func editableView() throws -> NSView {
        guard let view, let editable else {
            throw AppKitTestError(
                .unsupported,
                "Editing requires an AppKit text field or text view. Use requestFirstResponder() for a table, outline or custom text area."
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
