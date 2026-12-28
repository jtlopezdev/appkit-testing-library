// SPDX-FileCopyrightText: 2026 AppKitTesting contributors
// SPDX-License-Identifier: MPL-2.0

import AppKit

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
    func requireLocalKeyRoute<Value>(
        from first: NSView, client: NSControl?, route: KeyRoute, rechecking validate: () throws -> Value
    ) throws -> (Value, @MainActor () throws -> Void) {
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
        let result = try validate()
        // Reuse the original links and actions at delivery. Rebuilding the
        // route would accept a different, equally local target for Return.
        @MainActor func confirmRoute() throws {
            // A virtual recipient's AXWindow getter can redirect a responder
            // or the cancel button of an earlier field. Finish all destination
            // checks before the final comparison of the native links.
            try ControlAction.checkDestinations(actions, in: window)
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
            // A control's target or action getter can itself redirect an earlier
            // nextResponder. Check the original receiver last, before keyDown.
            for (receiver, next) in links.reversed() where receiver.nextResponder !== next {
                throw AppKitTestError(.stale, "The responder chain changed while checking control actions.")
            }
        }
        try confirmRoute()
        return (result, confirmRoute)
    }

    // Menu items aren't controls, but their actions have the same isolation
    // requirements, including native forwarding to another control.
    func requireLocalMenuTarget(
        _ target: AnyObject, action: Selector, rechecking validate: () throws -> Void
    ) throws {
        let binding = ControlAction.Binding(action: action, target: target)
        try binding.requireHandler(in: window)
        if let control = try binding.forwardedControl(in: window) {
            try requireLocalTarget(control, rechecking: validate)
        } else {
            try validate()
        }
        try requireLocalDestination(target, in: window)
    }

    func requireLocalTarget<Value>(
        _ control: NSControl, rechecking validate: () throws -> Value
    ) throws -> Value {
        let confirm = try localTargetCheck(for: control)
        let result = try validate()
        try confirm()
        return result
    }

    // Capture the original route once. A fresh resolution after a callback
    // could legitimize a replacement target or action in the same window.
    func localTargetCheck(for control: NSControl) throws -> @MainActor () throws -> Void {
        let action = try ControlAction(control, in: window)
        return { [window] in
            try ControlAction.checkDestinations([action], in: window)
            try action.confirm(in: window)
        }
    }
}

@MainActor
private struct ControlAction {
    @MainActor
    struct Binding {
        let action: Selector?
        let target: AnyObject?

        func requireHandler(in window: NSWindow) throws {
            guard let action else { return }
            if let target {
                // Even responds(to:) can run code in a different fixture.
                try requireLocalDestination(target, in: window)
                try Self.requireQuietAction(action, on: target)
            }
            // An implicit target can dispatch to the application's key window.
            guard let target, target.responds(to: action) else {
                throw AppKitTestError(
                    .unsupported, "Control routing needs an explicit target that handles its action.")
            }
            if target is NSAccessibilityElement {
                // The selector probe can change the virtual parent itself.
                try requireLocalDestination(target, in: window)
            }
        }

        // A target can be local while the standard action affects the desktop.
        // Custom handlers remain responsible for the operations they perform.
        private static func requireQuietAction(_ action: Selector, on target: AnyObject) throws {
            if target is NSWindow,
                [
                    #selector(NSWindow.makeKeyAndOrderFront(_:)), #selector(NSWindow.orderFront(_:)),
                    #selector(NSWindow.orderBack(_:)), #selector(NSWindow.orderFrontRegardless),
                    #selector(NSWindow.makeKey), #selector(NSWindow.makeMain),
                    #selector(NSWindow.toggleFullScreen(_:)), #selector(NSWindow.deminiaturize(_:)),
                ].contains(action)
            {
                throw AppKitTestError(.unsupported, "Use a visible test for window presentation.")
            }
            if target is NSWindowController, action == #selector(NSWindowController.showWindow(_:)) {
                throw AppKitTestError(.unsupported, "Use a visible test to show a window.")
            }
            if action == #selector(NSAccessibilityProtocol.accessibilityPerformShowMenu),
                target is NSResponder || target is NSCell || target is NSAccessibilityElement
            {
                throw AppKitTestError(.unsupported, "Use a visible test to open a menu.")
            }
            if target is NSText,
                [
                    #selector(NSText.copy(_:)), #selector(NSText.cut(_:)), #selector(NSText.paste(_:)),
                    #selector(NSText.copyFont(_:)), #selector(NSText.pasteFont(_:)),
                    #selector(NSText.copyRuler(_:)), #selector(NSText.pasteRuler(_:)),
                    #selector(NSTextView.pasteAsPlainText(_:)), #selector(NSTextView.pasteAsRichText(_:)),
                ].contains(action)
            {
                throw AppKitTestError(.unsupported, "Use a separate test for system pasteboard actions.")
            }
        }

        var destination: AnyObject? { action == nil ? nil : target }

        func confirm(action current: Selector?, target receiver: AnyObject?) throws {
            guard current == action, action == nil || receiver === target else {
                throw AppKitTestError(.stale, "The control's action changed during validation.")
            }
        }

        // These selectors cause a second native dispatch without any
        // application callback. Inspect the route without performing it.
        func forwardedControl(in window: NSWindow) throws -> NSControl? {
            guard let action, let target else { return nil }
            let click =
                action == #selector(NSControl.performClick(_:))
                || action == #selector(NSAccessibilityProtocol.accessibilityPerformPress)
            let adjust =
                action == #selector(NSAccessibilityProtocol.accessibilityPerformIncrement)
                || action == #selector(NSAccessibilityProtocol.accessibilityPerformDecrement)
            // A plain view may use performClick: as its own action name.
            guard click || adjust, target is NSControl || target is NSCell || target is NSAccessibilityElement
            else { return nil }
            try requireLocalDestination(target, in: window)
            let cell = target as? NSCell
            guard let control = (target as? NSControl) ?? (cell?.controlView as? NSControl),
                control.window === window, cell == nil || cell === control.cell,
                !Node.hasReadOnlyOwner(control),
                click ? control is NSButton || control is NSSwitch : control is NSSlider
            else {
                throw AppKitTestError(
                    .unsupported, "Forward to a local button, switch, slider or its primary cell.")
            }
            return control
        }
    }

    @MainActor
    private struct Link {
        let control: NSControl
        let cell: NSCell?
        let parent: NSView?
        let enabled: Bool
        let hidden: Bool
        let binding: Binding

        init(_ control: NSControl, in window: NSWindow) throws {
            guard control.window === window else {
                throw AppKitTestError(.stale, "The control left the hosted window.")
            }
            self.control = control
            cell = control.cell
            parent = control.superview
            enabled = control.isEnabled
            hidden = control.isHiddenOrHasHiddenAncestor
            binding = Binding(action: control.action, target: control.target)

            // AppKit can dispatch through an action cell even if the
            // control's overridden getters report a different binding.
            if let cell = cell as? NSActionCell {
                let action = cell.action
                let target = cell.target
                guard cell.controlView === control, action == binding.action,
                    action == nil || target === binding.target
                else {
                    try requireLocalDestination(cell, in: window)
                    if action != nil, let target { try requireLocalDestination(target, in: window) }
                    throw AppKitTestError(
                        .unsupported, "The control and its action cell must agree on routing.")
                }
            }
        }

        static func chain(from source: NSControl, via first: Binding, in window: NSWindow) throws -> [Self] {
            var next = first
            var seen = Set<ObjectIdentifier>()
            var result: [Self] = []
            while let control = try next.forwardedControl(in: window) {
                guard control !== source, seen.insert(ObjectIdentifier(control)).inserted else {
                    throw AppKitTestError(.unsupported, "Native control actions cannot form a cycle.")
                }
                let link = try Self(control, in: window)
                result.append(link)
                next = link.binding
            }
            return result
        }

        func confirm(in window: NSWindow, forwarded: Bool = false) throws {
            guard control.window === window, control.superview === parent, control.cell === cell,
                control.isEnabled == enabled, control.isHiddenOrHasHiddenAncestor == hidden,
                !forwarded || !Node.hasReadOnlyOwner(control)
            else {
                throw AppKitTestError(.stale, "A control changed during action validation.")
            }
            try binding.confirm(action: control.action, target: control.target)
            if let cell = cell as? NSActionCell {
                guard cell.controlView === control else {
                    throw AppKitTestError(.stale, "The action cell changed owners during validation.")
                }
                try binding.confirm(action: cell.action, target: cell.target)
            }
        }
    }

    private let primary: Link
    private let cancellation: (button: NSButtonCell?, binding: Binding)?
    private let forwarded: [Link]

    init(_ control: NSControl, in window: NSWindow, route: AppKitHost.Mount.KeyRoute? = nil) throws {
        primary = try Link(control, in: window)
        // Escape in a search field can fire the cancel cell's own action.
        // Snapshot both bindings before either target can run responds(to:).
        if route?.canCancelSearch == true, let search = control as? NSSearchField {
            let button = (search.cell as? NSSearchFieldCell)?.cancelButtonCell
            cancellation = (button, Binding(action: button?.action, target: button?.target))
        } else {
            cancellation = nil
        }
        // Snapshot all native links before any responds(to:) callback can
        // retarget a later button or mutate an earlier one.
        var links = try Link.chain(from: control, via: primary.binding, in: window)
        if let cancellation {
            links += try Link.chain(from: control, via: cancellation.binding, in: window)
        }
        forwarded = links
        try primary.binding.requireHandler(in: window)
        try cancellation?.binding.requireHandler(in: window)
        for link in forwarded { try link.binding.requireHandler(in: window) }
    }

    // A later AXWindow getter can move an already checked recipient to a
    // different window without changing its action or object identity.
    // Revisit earlier destinations across the whole responder route before
    // confirming the native bindings. Never retry a handler.
    static func checkDestinations(_ actions: [Self], in window: NSWindow) throws {
        var destinations: [AnyObject] = []
        for action in actions {
            for link in action.forwarded.reversed() {
                if let target = link.binding.destination { destinations.append(target) }
            }
            if let (button, binding) = action.cancellation {
                if let button { destinations.append(button) }
                if let target = binding.destination { destinations.append(target) }
            }
            if let target = action.primary.binding.destination { destinations.append(target) }
        }
        for target in destinations { try requireLocalDestination(target, in: window) }
        for target in destinations.dropLast().reversed() {
            try requireLocalDestination(target, in: window)
        }
    }

    func confirm(in window: NSWindow) throws {
        for link in forwarded.reversed() { try link.confirm(in: window, forwarded: true) }
        if let (button, binding) = cancellation {
            guard (primary.control.cell as? NSSearchFieldCell)?.cancelButtonCell === button else {
                throw AppKitTestError(.stale, "The search cancel button changed during validation.")
            }
            try binding.confirm(action: button?.action, target: button?.target)
        }
        try primary.confirm(in: window)
    }
}

@MainActor
func requireLocalDestination(_ target: AnyObject, in window: NSWindow) throws {
    guard !(target is NSApplication) else {
        throw AppKitTestError(.isolation, "The application is outside the hosted window's scope.")
    }
    if let element = target as? NSAccessibilityElement {
        try Node.requireLocalTarget(element, in: window)
        return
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
