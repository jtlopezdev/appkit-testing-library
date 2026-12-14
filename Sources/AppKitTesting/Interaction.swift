import AppKit

extension Element {
    /// Activates a native button through `performClick` or a virtual button
    /// through its accessibility action, exactly once. Always assert the outcome.
    /// With `requiringCenterHit`, first check the window's content view and the
    /// native button cell at its midpoint. No mouse event is dispatched. Use a
    /// visible test for pointer tracking, occlusion by other windows, and routing.
    public func press(requiringCenterHit: Bool = false) throws {
        let (host, node) = try live()
        try node.requireEnabled()
        let selector = #selector(NSAccessibilityProtocol.accessibilityPerformPress)
        guard [.button, .checkBox, .radioButton].contains(role),
            item.isAccessibilitySelectorAllowed(selector),
            node.view?.isAccessibilitySelectorAllowed(selector) != false
        else {
            throw AppKitTestError(
                .unsupported, "Press requires an accessible button, checkbox or radio button.")
        }
        if let button = node.view as? NSButton, !(button is NSPopUpButton),
            item === button || item === button.cell
        {
            if requiringCenterHit {
                try checkCenter(of: button, in: host.context())
            }
            try pressNative(button)
        } else if item is NSAccessibilityElement {
            guard !requiringCenterHit else {
                throw AppKitTestError(.unsupported, "A virtual button has no native center hit region.")
            }
            guard item.accessibilityPerformPress() else {
                throw AppKitTestError(.rejected, "The virtual element rejected its accessibility press.")
            }
        } else {
            throw AppKitTestError(
                .unsupported,
                "Press currently supports native NSButton controls and virtual NSAccessibilityElement buttons."
            )
        }
        try host.checkIsolation()
    }

    private func checkCenter(of button: NSButton, in mount: AppKitHost.Mount) throws {
        let center = NSPoint(x: button.bounds.midX, y: button.bounds.midY)
        let location = button.convert(center, to: nil)
        let point = button.convert(center, to: mount.root.superview)
        guard button.visibleRect.contains(center),
            mount.root.hitTest(point) === button,
            let event = NSEvent.mouseEvent(
                with: .leftMouseDown, location: location, modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: mount.window.windowNumber,
                context: nil, eventNumber: 0, clickCount: 1, pressure: 1
            ),
            let cell = button.cell,
            cell.hitTest(for: event, in: button.bounds, of: button).contains(.trackableArea)
        else {
            throw AppKitTestError(
                .notHittable,
                "The center of \(role.rawValue) \(name?.debugDescription ?? "<unnamed>") does not hit the button's tracking area."
            )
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
    /// This does not make the window key or synthesize a pointer click.
    public func focus() throws {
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
        let window = try host.context().window
        guard view.acceptsFirstResponder, window.makeFirstResponder(view),
            try hasFocus()
        else {
            throw AppKitTestError(.rejected, "The control did not become the window's first responder.")
        }
        try host.checkIsolation()
    }

    /// Checks actual responder identity, including a text field's shared editor.
    public func hasFocus() throws -> Bool {
        let (host, node) = try live()
        guard let view = node.view, let responder = try host.context().window.firstResponder else {
            return false
        }
        return responder === view || (view as? NSControl)?.currentEditor() === responder
    }

    private func live() throws -> (AppKitHost, Node) {
        guard let host else {
            throw AppKitTestError(
                .closed, "The host has been released. Retain it for the duration of the test.")
        }
        return (host, try resolve(in: host, nodes: host.nodes()))
    }
}

extension Node {
    func requireEnabled() throws {
        guard enabled else {
            throw AppKitTestError(
                .disabled, "The \(role.rawValue) \(name?.debugDescription ?? "<unnamed>") is disabled.")
        }
    }
}
