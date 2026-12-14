// SPDX-FileCopyrightText: 2026 AppKitTesting contributors
// SPDX-License-Identifier: MPL-2.0

import AppKit

extension Element {
    /// Activates a native button or switch through `performClick` or a virtual button
    /// through its accessibility action, exactly once. Always assert the outcome.
    /// With `requiringCenterHit`, first check the window's content view and the
    /// native button cell at its midpoint. No mouse event is dispatched. Use a
    /// visible test for pointer tracking, occlusion by other windows, and routing.
    public func press(requiringCenterHit: Bool = false) throws {
        let (host, node) = try pressTarget()
        if let control = node.view as? NSControl,
            (control is NSButton && !(control is NSPopUpButton)) || control is NSSwitch,
            item === control || item === control.cell
        {
            if requiringCenterHit { try node.requireCenterHit(in: host) }
            try requireLocalTarget(control)
            control.performClick(nil)
            try host.checkIsolation()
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

    private func pressTarget() throws -> (AppKitHost, Node) {
        let (host, node) = try activationTarget()
        try node.requirePress()
        return (host, node)
    }

    /// Check both snapshots. A virtual child can acquire or lose a segment
    /// or stepper owner between discovery and activation.
    func activationTarget() throws -> (AppKitHost, Node) {
        let failure = AppKitTestError(
            .unsupported, "Segment or stepper activation can stop the test run loop. Use a visible test.")
        if requiresVisibleActivation { throw failure }
        let current = try live()
        if current.1.requiresVisibleActivation { throw failure }
        return current
    }

    private func deliverAccessibilityPress(in host: AppKitHost) throws {
        let accepted = item.accessibilityPerformPress()
        try host.checkIsolation()
        guard accepted else {
            throw AppKitTestError(.rejected, "The element rejected its accessibility press.")
        }
    }

    func requireLocalTarget(_ control: NSControl) throws {
        // An implicit target starts at the application's key window. It can
        // dispatch to an unrelated responder outside this test's fixture.
        guard let action = control.action else { return }
        guard let target = control.target, target.responds(to: action) else {
            throw AppKitTestError(
                .unsupported, "Control routing needs an explicit target that handles its action.")
        }
        // Reject targets tied to a different window without loading a controller
        // just to inspect its owner. Ordinary model targets have no window.
        let destination: NSWindow? =
            switch target {
            case let view as NSView: view.window
            case let controller as NSViewController: controller.viewIfLoaded?.window
            case let controller as NSWindowController where controller.isWindowLoaded: controller.window
            case let window as NSWindow: window
            default: nil
            }
        if let destination, destination !== control.window {
            throw AppKitTestError(.isolation, "The control's action targets a different window.")
        }
    }

    /// Asks this window to make a text field or text view its first responder.
    /// Set requiringCenterHit to reject a covered or clipped center before focusing.
    /// This does not make the window key or synthesize a pointer click.
    public func focus(requiringCenterHit: Bool = false) throws {
        let (host, node) = try live()
        guard let view = node.view, let editable = node.editable else {
            throw AppKitTestError(.unsupported, "Focus requires an editable AppKit text field or text view.")
        }
        // A stock NSTextView can be editable while reporting AXEnabled false.
        // Its editing policy belongs to NSTextView, which is not an NSControl.
        if view is NSControl { try node.requireEnabled() }
        guard editable else {
            throw AppKitTestError(.disabled, "The text control is read-only.")
        }
        if requiringCenterHit { try node.requireCenterHit(in: host) }
        try makeFirstResponder(view, in: host)
    }

    /// Requests keyboard focus for a custom NSView with the text-area role.
    /// Plain NSView can report AXEnabled false even when it accepts keys. AppKit
    /// decides responder eligibility here. Verify the effect of subsequent input.
    /// For editable NSTextField and NSTextView controls use focus().
    public func requestFirstResponder() throws {
        let (host, _) = try live()
        guard role == .textArea, let view = item as? NSView,
            !(view is NSControl), !(view is NSTextView)
        else {
            throw AppKitTestError(
                .unsupported, "Request a custom text area or use focus() for a text control.")
        }
        try makeFirstResponder(view, in: host)
    }

    private func makeFirstResponder(_ view: NSView, in host: AppKitHost) throws {
        let window = try host.context().window
        let accepted = view.acceptsFirstResponder && window.makeFirstResponder(view)
        try host.checkIsolation()
        guard accepted, try hasFocus() else {
            throw AppKitTestError(.rejected, "The control did not become the window's first responder.")
        }
    }

    /// Checks actual responder identity, including a text field's shared editor.
    public func hasFocus() throws -> Bool {
        try live().1.focused
    }

    func live() throws -> (AppKitHost, Node) {
        guard let host else {
            throw AppKitTestError(
                .closed, "The host has been released. Retain it for the duration of the test.")
        }
        return (host, try resolve(in: host, nodes: host.nodes()))
    }
}

extension Node {
    fileprivate func requirePress() throws {
        try requireEnabled()
        guard [.button, .checkBox, .radioButton].contains(role),
            Self.permits(#selector(NSAccessibilityProtocol.accessibilityPerformPress), on: item)
        else {
            throw AppKitTestError(
                .unsupported, "Press requires an accessible button, checkbox, radio button or switch.")
        }
    }

    fileprivate func requireCenterHit(in host: AppKitHost) throws {
        let measurement = try geometry(in: host.context())
        try host.checkIsolation()
        guard measurement.isCenterHittable else {
            throw AppKitTestError(
                .notHittable,
                "The center of \(role.rawValue) \(name?.debugDescription ?? "<unnamed>") does not hit its target."
            )
        }
    }

    func requireEnabled() throws {
        guard enabled else {
            throw AppKitTestError(
                .disabled, "The \(role.rawValue) \(name?.debugDescription ?? "<unnamed>") is disabled.")
        }
    }
}
