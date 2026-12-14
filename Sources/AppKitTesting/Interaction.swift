// SPDX-FileCopyrightText: 2026 AppKitTesting contributors
// SPDX-License-Identifier: MPL-2.0

import AppKit

extension Element {
    /// Activates a native button or switch through `performClick` or a virtual button
    /// through its accessibility action, exactly once. Always assert the outcome.
    /// Configured actions need an explicit target. A changed action or target
    /// during final validation, an application target or another window is rejected.
    /// Rechecks permission and enabled state after inspecting the tree.
    /// With `requiringCenterHit`, first check the window's content view and the
    /// native button cell at its midpoint. No mouse event is dispatched. Use a
    /// visible test for pointer tracking, occlusion by other windows, and routing.
    public func press(requiringCenterHit: Bool = false) throws {
        let (host, node) = try pressTarget()
        if let control = node.view as? NSControl,
            (control is NSButton && !(control is NSPopUpButton)) || control is NSSwitch,
            item === control || item === control.cell
        {
            try host.context().requireLocalTarget(control) {
                // Resolving the target can install an overlay or revoke Press.
                // The hit test and permission check can in turn change the tree.
                if requiringCenterHit { try node.requireCenterHit(in: host) }
                try node.requirePress()
                try revalidatePress()
            }
            try host.deliver { control.performClick(nil) }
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
    public func focus(requiringCenterHit: Bool = false) throws {
        let (host, node) = try live()
        let view = try node.editableView()
        try makeFirstResponder(view, in: host, requiresEditing: true, requiringCenterHit: requiringCenterHit)
    }

    /// Requests keyboard focus for a native table or outline, or for a custom
    /// NSView with the text-area role. Leaves row selection to AppKit.
    /// Plain NSView can report AXEnabled false even when it accepts keys. AppKit
    /// decides responder eligibility here. Verify the effect of subsequent input.
    /// For editable NSTextField and NSTextView controls use focus().
    public func requestFirstResponder() throws {
        let (host, node) = try activationTarget()
        if let table = item as? NSTableView, role == .table || role == .outline {
            try node.requireEnabled()
            try makeFirstResponder(table, in: host, requiresEditing: false)
            return
        }
        guard role == .textArea, let view = item as? NSView,
            !(view is NSControl), !(view is NSTextView)
        else {
            throw AppKitTestError(
                .unsupported, "Request a table, outline or custom text area. Use focus() for a text control.")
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
            if requiringCenterHit { try activationTarget().1.requireCenterHit(in: host) }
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
        let accepted = try host.deliver { canFocus && mount.window.makeFirstResponder(view) }
        guard accepted, try hasFocus() else {
            throw AppKitTestError(.rejected, "The control did not become the window's first responder.")
        }
    }

    /// Checks actual responder identity, including a text field's shared editor.
    public func hasFocus() throws -> Bool {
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
        let node = try resolve(in: host, traversal: tree)
        if forActivation && tree.requiresVisibleActivation(node) { throw visibleOnly() }
        return (host, node)
    }
}

extension Node {
    fileprivate func editableView() throws -> NSView {
        guard let view, let editable else {
            throw AppKitTestError(.unsupported, "Focus requires an editable AppKit text field or text view.")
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

    func requireCenterHit(in host: AppKitHost) throws {
        let measurement = try geometry(in: host.context())
        try host.checkIsolation()
        guard measurement.isCenterHittable else {
            throw AppKitTestError(
                .notHittable,
                "The center of \(role.rawValue) \(name?.debugDescription ?? "<unnamed>") does not hit its target."
            )
        }
    }
}

@MainActor
extension AppKitHost.Mount {
    var focusedField: NSTextField? {
        let responder = window.firstResponder
        if let editor = responder as? NSTextView, editor.isFieldEditor {
            return editor.delegate as? NSTextField
        }
        return responder as? NSTextField
    }

    // Inherited keyDown and keyUp can forward to the next responder. Inspect
    // the chain to the hosted window without walking on into NSApp. A later
    // target's responds(to:) can change an earlier link or action.
    func requireLocalKeyRoute(
        from first: NSView, client: NSControl?, route: KeyRoute, rechecking validate: () throws -> Void
    ) throws {
        var links: [(NSResponder, NSResponder?)] = []
        var actions: [ControlAction] = []
        var seen = Set<ObjectIdentifier>()
        if let client { actions.append(try ControlAction(client, in: window, route: route)) }
        var responder: NSResponder = first
        while responder !== window {
            guard seen.insert(ObjectIdentifier(responder)).inserted else {
                throw AppKitTestError(.unsupported, "Keyboard input requires an acyclic responder chain.")
            }
            try requireLocalDestination(responder, in: window)
            if responder !== first, responder !== client, let view = responder as? NSView {
                try route.requireSafeReceiver(view)
            }
            if let control = responder as? NSControl, control !== client {
                actions.append(try ControlAction(control, in: window, route: route))
            }
            let next = responder.nextResponder
            links.append((responder, next))
            guard let next else { break }
            responder = next
        }
        try validate()
        for (receiver, next) in links {
            if receiver !== first, receiver !== client, let view = receiver as? NSView {
                try route.requireSafeReceiver(view)
            }
            guard receiver.nextResponder === next else {
                throw AppKitTestError(.stale, "The keyboard responder chain changed during validation.")
            }
            try requireLocalDestination(receiver, in: window)
        }
        for action in actions { try action.confirm(in: window) }
    }

    func requireLocalTarget(_ control: NSControl, rechecking validate: () throws -> Void = {}) throws {
        let action = try ControlAction(control, in: window)
        try validate()
        try action.confirm(in: window)
    }
}

@MainActor
private struct ControlAction {
    @MainActor
    private struct Binding {
        let action: Selector?
        let target: AnyObject?

        func requireHandler() throws {
            guard let action else { return }
            // An implicit target can dispatch to the application's key window.
            guard let target, target.responds(to: action) else {
                throw AppKitTestError(
                    .unsupported, "Control routing needs an explicit target that handles its action.")
            }
        }

        func confirm(action current: Selector?, target receiver: AnyObject?, in window: NSWindow) throws {
            guard current == action, action == nil || receiver === target else {
                throw AppKitTestError(.stale, "The control's action changed during validation.")
            }
            if action != nil, let target { try requireLocalDestination(target, in: window) }
        }
    }

    private let control: NSControl
    private let primary: Binding
    private let cancellation: (button: NSButtonCell?, binding: Binding)?

    init(_ control: NSControl, in window: NSWindow, route: AppKitHost.Mount.KeyRoute? = nil) throws {
        guard control.window === window else {
            throw AppKitTestError(.stale, "The control left the hosted window.")
        }
        self.control = control
        primary = Binding(action: control.action, target: control.target)
        // Escape in a search field can fire the cancel cell's own action.
        // Snapshot both bindings before either target can run responds(to:).
        if route?.canCancelSearch == true, let search = control as? NSSearchField {
            let button = (search.cell as? NSSearchFieldCell)?.cancelButtonCell
            cancellation = (button, Binding(action: button?.action, target: button?.target))
        } else {
            cancellation = nil
        }
        try primary.requireHandler()
        try cancellation?.binding.requireHandler()
    }

    // Selector checks and the final scope lookup can both run fixture code.
    // A target can also keep its identity while moving to another window.
    func confirm(in window: NSWindow) throws {
        if let (button, binding) = cancellation {
            guard (control.cell as? NSSearchFieldCell)?.cancelButtonCell === button else {
                throw AppKitTestError(.stale, "The search cancel button changed during validation.")
            }
            if let button { try requireLocalDestination(button, in: window) }
            try binding.confirm(action: button?.action, target: button?.target, in: window)
        }
        guard control.window === window else {
            throw AppKitTestError(.stale, "The control left the hosted window during validation.")
        }
        try primary.confirm(action: control.action, target: control.target, in: window)
    }
}

@MainActor
private func requireLocalDestination(_ target: AnyObject, in window: NSWindow) throws {
    guard !(target is NSApplication) else {
        throw AppKitTestError(.isolation, "The application is outside the hosted window's scope.")
    }
    // Reject targets tied to a different window without loading a controller
    // just to inspect its owner. Ordinary model targets have no window.
    let destination: NSWindow? =
        switch target {
        case let view as NSView: view.window
        case let cell as NSCell: cell.controlView?.window
        case let controller as NSViewController: controller.viewIfLoaded?.window
        case let controller as NSWindowController where controller.isWindowLoaded: controller.window
        case let window as NSWindow: window
        default: nil
        }
    if let destination, destination !== window {
        throw AppKitTestError(.isolation, "The input route reaches a different window.")
    }
}
