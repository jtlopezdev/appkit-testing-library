import AppKit

extension Element {
    /// Activates a native button through `performClick` or a virtual button
    /// through its accessibility action, exactly once. Always assert the outcome.
    /// With `requiringCenterHit`, first check the window's content view and the
    /// native button cell at its midpoint. No mouse event is dispatched. Use a
    /// visible test for pointer tracking, occlusion by other windows, and routing.
    public func press(requiringCenterHit: Bool = false) throws {
        let (host, node) = try live()
        try node.requirePress()
        if let button = node.view as? NSButton, !(button is NSPopUpButton),
            item === button || item === button.cell
        {
            if requiringCenterHit { try node.requireCenterHit(in: host) }
            try pressNative(button)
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
        let (host, node) = try live()
        try node.requirePress()
        guard item is NSAccessibilityElement || (item is NSView && !(item is NSControl)) else {
            throw AppKitTestError(
                .unsupported, "Accessibility presses require a custom NSView or virtual button.")
        }
        try deliverAccessibilityPress(in: host)
    }

    private func deliverAccessibilityPress(in host: AppKitHost) throws {
        let accepted = item.accessibilityPerformPress()
        try host.checkIsolation()
        guard accepted else {
            throw AppKitTestError(.rejected, "The element rejected its accessibility press.")
        }
    }

    private func pressNative(_ button: NSButton) throws {
        // An implicit target starts at the application's key window. It can
        // dispatch to an unrelated responder outside this test's fixture.
        if let action = button.action {
            guard let target = button.target, target.responds(to: action) else {
                throw AppKitTestError(
                    .unsupported, "Button routing needs an explicit target that handles its action.")
            }
        }
        // The AppKit cell's AX press can return false even after delivering
        // the action. Never retry it or manually invoke a target.
        button.performClick(nil)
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
                .unsupported, "Press requires an accessible button, checkbox or radio button.")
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
