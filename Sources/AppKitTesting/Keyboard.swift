// SPDX-FileCopyrightText: 2026 AppKitTesting contributors
// SPDX-License-Identifier: MPL-2.0

import AppKit

extension AppKitHost {
    /// Navigation and editing keys sent directly to the window's current responder.
    public enum Key: String, CaseIterable, Sendable {
        /// Tab. Use `modifiers: .shift` to go backward. Fields can commit and text views can insert a tab.
        case tab
        /// The backward Delete key, distinct from Forward Delete.
        case delete
        /// Escape. A search field can send a separate cancel action.
        case escape
        /// Return. The current responder decides whether to commit or insert a newline.
        case `return`
        /// Left Arrow. The layout engine determines visual movement.
        case leftArrow
        /// Right Arrow. The layout engine determines visual movement.
        case rightArrow
        /// Up Arrow. Command-Up requires an editable text responder.
        case upArrow
        /// Down Arrow. Opening a search menu or combo list requires a visible test.
        case downArrow
        /// Home. The recipient may scroll without changing its selection.
        case home
        /// End. The recipient may scroll without changing its selection.
        case end
        /// Forward Delete, distinct from the backward Delete key.
        case forwardDelete
    }

    /// Types printable US ASCII using local key-down and key-up events.
    /// Each character uses the corresponding ANSI key with Shift when needed.
    /// This does not send separate `flagsChanged` events. XCUITest can use
    /// different keys for the same text when typing a string in bulk.
    /// Each event goes to the content's current first responder. Use
    /// `Element.typePrintableASCII(_:)` to stop if the recipient changes. App-level
    /// shortcuts and custom window event routing require a visible test.
    /// Calls can share an undo group. For event-based undo, wait for the
    /// editor's undo manager to close its group before a separate edit.
    /// Checks the responder chain and explicit control targets before each
    /// event. Routes to another window, steppers, segments or pop-up buttons are refused.
    /// A borrowed window must have a window number for key events. Each
    /// event must identify that window and the responder must still have focus.
    /// An error after key-down can leave a partial edit. Never retry the input.
    public func typePrintableASCII(_ text: String) throws {
        remember("typePrintableASCII")
        try checkIsolation()
        let strokes = try text.map { try Stroke(character: $0) }
        for stroke in strokes { try send(stroke) }
    }

    /// Sends a down/up pair to the current responder with Shift or Option.
    /// The responder receives the event directly. With
    /// `try host.pressKey(.return, modifiers: .shift)`, `keyDown(with:)` can
    /// read Shift from `event.modifierFlags`. A delegate reading
    /// `NSApp.currentEvent` may see nil or an unrelated event. If Find uses
    /// that value to choose Previous, test Shift-Return in a visible app.
    ///
    /// Command-arrows, with optional Shift, require an editable NSTextView
    /// or active field editor. They deliver only keyDown, as observed in
    /// XCUITest on macOS 27.2.1. This bypasses menu and shortcut lookup.
    /// For Tab and Shift-Tab in a field, the linked key views in that
    /// direction must stay in the hosted content through validation.
    /// Tab and Shift-Tab from a focused NSButton, including Option variants,
    /// require visible window routing. Shortcut offers remain separate.
    /// A field can commit on Return without activating the default button.
    /// Escape checks a search field's separate cancel button action.
    /// One key event can trigger multiple native action callbacks.
    /// Use a visible test for Down in a combo box and Command-Down in a
    /// search field with a menu. Both keys can present a popup.
    public func pressKey(_ key: Key, modifiers: NSEvent.ModifierFlags = []) throws {
        remember("pressKey")
        if modifiers.contains(.command) {
            guard modifiers.isSubset(of: [.command, .shift]),
                [.leftArrow, .rightArrow, .upArrow, .downArrow].contains(key)
            else {
                throw AppKitTestError(.unsupported, "Use Command only with arrows and optional Shift.")
            }
        } else if !modifiers.isSubset(of: [.shift, .option]) {
            throw AppKitTestError(.unsupported, "Use Shift or Option with editing keys.")
        }
        try send(
            Stroke(key, modifiers: modifiers, includeNumericPad: arrowKeysIncludeNumericPad),
            for: .editing(key, modifiers))
    }

    /// Asks the focused content responder once whether it handles this key
    /// equivalent. Returns that responder's answer. No key is replayed on
    /// refusal, and the host never searches windows or the application menu.
    /// Rejects nested controls and custom shortcut handlers, allowing passive
    /// text labels directly inside a button with no label action or target.
    /// The same menu-opening keys refused by pressKey are also refused here.
    /// A custom responder may still run its own handlers.
    public func performKeyEquivalent(_ key: Key, modifiers: NSEvent.ModifierFlags = []) throws -> Bool {
        remember("performKeyEquivalent")
        guard modifiers.isSubset(of: [.shift, .option, .control, .command]) else {
            throw AppKitTestError(.unsupported, "Provide only Shift, Option, Control or Command.")
        }
        let mount = try context()
        let stroke = Stroke(key, modifiers: modifiers, includeNumericPad: arrowKeysIncludeNumericPad)
        let (responder, event, confirm) = try mount.prepareInput(for: .shortcut(key, modifiers)) {
            try stroke.event(.keyDown, in: mount.window)
        }
        return try deliver(validating: confirm) { responder.performKeyEquivalent(with: event) }
    }

    /// Offers a Unicode string once to the focused text input client.
    /// Rechecks editability, focus and the field editor's client during validation.
    /// The client can transform or decline the edit. One offer can trigger
    /// multiple delegate calls for marked text. Check the result and selection.
    /// This does not synthesize keystrokes or exercise an input method.
    public func insertText(_ text: String) throws {
        remember("insertText")
        let (responder, _, confirm) = try context().prepareInput(for: .commit) {}
        guard let client = responder as? any NSTextInputClient else {
            throw AppKitTestError(.unsupported, "The focused view does not accept text input.")
        }
        try deliver(validating: confirm) {
            client.insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0))
        }
    }

    fileprivate func send(
        _ stroke: Stroke, for route: Mount.KeyRoute = .typing, to recipient: FocusedInput? = nil
    ) throws {
        let mount = try context()
        let window = mount.window
        // The foreground editor receives no keyUp with Command held.
        let phases: [NSEvent.EventType] = stroke.flags.contains(.command) ? [.keyDown] : [.keyDown, .keyUp]
        for type in phases {
            // Editing may end, transfer focus to another field, or leave the
            // content entirely during keyDown. Recheck before every delivery.
            if recipient == nil, type == .keyUp && window.firstResponder === window { return }
            try recipient?.confirmFocus()
            let (responder, event, confirm) = try mount.prepareInput(for: route, phase: type) {
                let event = try stroke.event(type, in: window)
                try recipient?.validate()
                return event
            }
            try recipient?.confirmFocus()
            // Direct keyDown can miss visible Tab navigation from a button.
            // Still deliver keyUp when a field moved focus to the button.
            if type == .keyDown, responder is NSButton, case .editing(let key, _) = route,
                key == .tab
            {
                throw AppKitTestError(.unsupported, "Use a visible test for Tab or Shift-Tab from a button.")
            }
            @MainActor func confirmDelivery() throws {
                try recipient?.confirmRecipient()
                try confirm()
            }
            try deliver(validating: confirmDelivery) {
                if type == .keyDown {
                    responder.keyDown(with: event)
                } else {
                    responder.keyUp(with: event)
                }
            }
            try recipient?.confirmFocus()
        }
    }
}

// Capture before traversing the tree. A getter can transfer the same editor
// to a different field, or replace the editor without replacing the field.
@MainActor
struct FocusedInput {
    let element: Element
    private let originalNode: Node
    let host: AppKitHost
    let mount: AppKitHost.Mount
    private let responder: NSView
    private let client: NSTextField?
    private let generation: UInt64?

    init(_ element: Element, samplingSelection: Bool = false) throws {
        guard let host = element.host else { throw AppKitTestError(.closed, "The host has been released.") }
        self.host = host
        self.element = element
        mount = try host.context()
        generation = mount.focusGeneration
        guard let responder = mount.window.firstResponder as? NSView else {
            throw AppKitTestError(.noFocus, "The original element needs keyboard focus.")
        }
        self.responder = responder
        client = mount.focusedField
        // The first traversal also calls identity getters. Only preflight
        // the exact native client already focused inside this mount.
        if samplingSelection, responder is NSTextView {
            let owner = client ?? responder
            if mount.contains(owner), element.item === owner || element.item === client?.cell {
                try element.requireSelectionPermissions()
            }
        }
        originalNode = try element.live(forActivation: true).1
        try validate(originalNode)
    }

    var hasOriginalFocus: Bool {
        mount.window.firstResponder === responder && mount.focusedField === client
            && mount.focusGeneration == generation
    }

    func confirmFocus() throws {
        guard hasOriginalFocus else {
            throw AppKitTestError(.noFocus, "The original responder or field editor client lost focus.")
        }
    }

    // The last isolation read runs after traversal. Recheck the native client
    // here without starting another traversal (which would read isolation again).
    func confirmRecipient() throws {
        try confirmFocus()
        try validate(originalNode.recheckIdentity())
        guard mount.contains(client ?? responder), mount.contains(responder)
        else { throw AppKitTestError(.stale, "The input left its original scope.") }
        if let client, client !== responder, client.currentEditor() !== responder {
            throw AppKitTestError(.noFocus, "The original field is no longer editing.")
        }
        if client?.isEditable == false {
            throw AppKitTestError(.disabled, "The original field became read-only.")
        }
        try confirmFocus()
        try host.requireOpen()
    }

    func validate() throws {
        try validate(element.live(forActivation: true).1)
    }

    private func validate(_ node: Node) throws {
        guard let view = node.view, view === (client ?? responder),
            element.item === view || element.item === (view as? NSControl)?.cell
        else { throw AppKitTestError(.noFocus, "The original element needs keyboard focus.") }
        // A standalone NSTextView can accept keys while reporting AXEnabled
        // false. Terminals also handle keys in a read-only text view.
        if !(view is NSTextView) { try node.requireEnabled() }
        try confirmFocus()
    }

    // Use the exact responder validated against the original node. Asking
    // a borrowed window again can nominate a different, unchecked editor.
    var originalTextEditor: NSTextView? { responder as? NSTextView }

    // Never traverse or lay out the tree inside a layout callback. Recheck
    // the recipient, including a shared editor's current client.
    func checkSamplingAccess() throws {
        try host.requireOpen()
        try confirmFocus()
        // Even an accessibility identity getter can consult selectedRanges.
        // Check the original grant before asking for identity, then check
        // again after identity and isolation callbacks before a native read.
        try element.requireSelectionPermissions(on: originalNode)
        try confirmRecipient()
        try element.requireSelectionAccess(to: originalNode, in: host)
        try confirmFocus()
    }

    func finish() throws {
        try confirmFocus()
        _ = try mount.contentResponder(for: .typing, rechecking: validate)
        try confirmFocus()
        try host.checkIsolation()
        try confirmRecipient()
    }
}

extension AppKitHost.Mount {
    enum KeyRoute {
        case typing
        case commit
        case shortcut(AppKitHost.Key, NSEvent.ModifierFlags)
        case editing(AppKitHost.Key, NSEvent.ModifierFlags)

        var canCancelSearch: Bool {
            switch self {
            case .editing(.escape, _), .shortcut(.escape, _): true
            default: false
            }
        }

        // Custom text input clients need not subclass NSTextView. Check
        // editability inside route validation because a getter can move focus.
        @MainActor
        func requireEditorIfNeeded(_ responder: NSView) throws {
            switch self {
            case .commit: break
            case .editing(_, let modifiers) where modifiers.contains(.command):
                guard responder is NSTextView else {
                    throw AppKitTestError(.unsupported, "Command-arrow navigation requires a text editor.")
                }
            default: return
            }
            if let editor = responder as? NSTextView, !editor.isEditable {
                throw AppKitTestError(.disabled, "The focused editor is read-only.")
            }
        }

        // Check the field editor's client and possible forwarding destinations
        // as well as the first responder. An inherited keyDown can pass the
        // event on to a different control that enters native menu tracking.
        @MainActor
        func requireSafeReceiver(_ view: NSView) throws {
            guard !Node.hasReadOnlyOwner(view) else {
                throw AppKitTestError(
                    .unsupported, "Use a visible test for segment, stepper or pop-up button keyboard input.")
            }
            switch self {
            case .editing(.downArrow, let flags), .shortcut(.downArrow, let flags):
                if flags.isEmpty, view is NSComboBox {
                    throw AppKitTestError(.unsupported, "Use a visible test to open the combo box.")
                }
                if flags == .command, let search = view as? NSSearchField, search.searchMenuTemplate != nil {
                    throw AppKitTestError(.unsupported, "Use a visible test to open the search menu.")
                }
            default: break
            }
        }
    }

    // A field's Tab route is separate from the responder chain. AppKit can
    // commit and ask another window's field whether it accepts focus, even
    // when it never transfers focus there. Follow raw links so validation
    // doesn't itself ask a foreign view or skip a disabled intermediate.
    @MainActor
    private struct FieldTabPath {
        private let backward: Bool
        private var links: [(NSView, NSView?)] = []

        init?(from field: NSTextField?, in mount: AppKitHost.Mount, route: KeyRoute, phase: NSEvent.EventType)
            throws
        {
            guard phase == .keyDown, let field, case .editing(let key, let flags) = route,
                key == .tab, !flags.contains(.option)
            else { return nil }
            backward = flags.contains(.shift)
            var seen = Set<ObjectIdentifier>()
            var current: NSView? = field
            while let view = current, seen.insert(ObjectIdentifier(view)).inserted {
                guard owns(view, in: mount) else {
                    throw AppKitTestError(.isolation, "The field's Tab path leaves the hosted content.")
                }
                current = neighbor(of: view)
                links.append((view, current))
            }
        }

        func confirm(in mount: AppKitHost.Mount) throws {
            for (view, next) in links.reversed() {
                guard owns(view, in: mount), neighbor(of: view) === next else {
                    throw AppKitTestError(.stale, "The field's Tab path changed during validation.")
                }
            }
        }

        private func owns(_ view: NSView, in mount: AppKitHost.Mount) -> Bool {
            view.window === mount.window && (view === mount.root || view.isDescendant(of: mount.root))
        }

        private func neighbor(of view: NSView) -> NSView? {
            backward ? view.previousKeyView : view.nextKeyView
        }
    }

    @MainActor
    fileprivate func contains(_ view: NSView) -> Bool {
        view.window === window && !view.isHiddenOrHasHiddenAncestor
            && (view === root || view.isDescendant(of: root))
    }

    @MainActor
    func contentResponder(for route: KeyRoute, rechecking validate: () throws -> Void = {}) throws -> NSView {
        try prepareInput(for: route, validate).0
    }

    // Asking a borrowed window for its number can move focus, even between
    // clients of the same editor. Capture the route first and confirm it
    // after event construction, before passing the event to a handler.
    @MainActor
    func prepareInput<Value>(
        for route: KeyRoute, phase: NSEvent.EventType = .keyDown, _ prepare: () throws -> Value
    ) throws -> (NSView, Value, @MainActor () throws -> Void) {
        guard let responder = window.firstResponder as? NSView, contains(responder) else {
            throw AppKitTestError(
                .noFocus,
                "No content view has focus. Call focus() or verify the action that should focus it."
            )
        }
        let field = focusedField
        func confirmFocus() throws {
            // A field editor can stay first responder while switching clients.
            guard window.firstResponder === responder, focusedField === field, contains(responder) else {
                throw AppKitTestError(.noFocus, "Keyboard focus changed during input validation.")
            }
        }
        let client = field ?? responder as? NSControl
        let path = try FieldTabPath(from: field, in: self, route: route, phase: phase)
        func requireEligibleResponder() throws {
            try route.requireSafeReceiver(responder)
            if let field, field !== responder { try route.requireSafeReceiver(field) }
            try route.requireEditorIfNeeded(responder)
            // A field may keep its shared editor after becoming disabled.
            // A standalone text view can be editable with AXEnabled false.
            guard let client else { return }
            let enabled = #selector(NSAccessibilityProtocol.isAccessibilityEnabled)
            guard client.isAccessibilitySelectorAllowed(enabled),
                client.cell?.isAccessibilitySelectorAllowed(enabled) != false
            else {
                throw AppKitTestError(.unsupported, "The focused control denied an enabled-state check.")
            }
            guard client.isEnabled, client.isAccessibilityEnabled(),
                client.cell?.isAccessibilityEnabled() != false
            else {
                throw AppKitTestError(.disabled, "The focused control is disabled.")
            }
            if field?.isEditable == false {
                throw AppKitTestError(.disabled, "The focused field is read-only.")
            }
        }
        // Search fields can dispatch edits before Return or a focus change.
        // Check both sides of target resolution, which can run fixture code.
        try requireEligibleResponder()
        let (result, confirmRoute) = try requireLocalKeyRoute(from: responder, client: client, route: route) {
            let prepared = try prepare()
            if case .shortcut = route, try hasShortcutHandler(below: responder) {
                throw AppKitTestError(
                    .unsupported, "The focused view contains another control or shortcut handler.")
            }
            try requireEligibleResponder()
            try confirmFocus()
            try path?.confirm(in: self)
            return prepared
        }
        // Keep the original field even when the host is following focus
        // between events. A single prepared event must never change clients.
        func confirmDestination() throws {
            try path?.confirm(in: self)
            try confirmFocus()
            if let editor = responder as? NSTextView, editor.isFieldEditor {
                guard let field, field.currentEditor() === editor, contains(field) else {
                    throw AppKitTestError(
                        .noFocus, "The field editor has no active client in this content view.")
                }
            }
            try confirmFocus()
        }
        try confirmDestination()
        return (
            responder, result,
            {
                try confirmFocus()
                try requireEligibleResponder()
                try confirmRoute()
                try confirmDestination()
            }
        )
    }
}

extension Element {
    /// Type only while this exact native view or field editor client keeps focus.
    /// Does not focus it. Checks the entire string before sending any events, then
    /// checks each down and up, including the final release. Owned windows also
    /// detect changes through makeFirstResponder between checks. A read-only terminal
    /// can handle keys itself. Verify the resulting text or shell output separately.
    /// An error can follow partial delivery. Do not retry.
    public func typePrintableASCII(_ text: String) throws {
        host?.remember("typePrintableASCII")
        let strokes = try text.map { try Stroke(character: $0) }
        let recipient = try FocusedInput(self)
        for stroke in strokes { try recipient.host.send(stroke, to: recipient) }
        try recipient.finish()
    }

    /// Offers one key-down event directly to this native button. AppKit matches
    /// its key equivalent. Returns the button's answer even if it already acted.
    /// The host does not commit the active field before offering Return.
    /// No focus change, menu lookup, key-up or fallback click is performed.
    /// Rejects nested controls except passive, actionless text labels directly
    /// inside the button. Also rejects descendant key-equivalent handlers.
    public func performKeyEquivalent(_ key: AppKitHost.Key, modifiers: NSEvent.ModifierFlags = []) throws
        -> Bool
    {
        host?.remember("performKeyEquivalent")
        guard modifiers.isSubset(of: [.shift, .option, .control, .command]) else {
            throw AppKitTestError(.unsupported, "Provide only Shift, Option, Control or Command.")
        }
        return try offerShortcut { Stroke(key, modifiers: modifiers, includeNumericPad: $0) }
    }

    /// Offers a printable US Command shortcut to this native button once.
    /// Use "s" for Command-S or "S" for Command-Shift-S. Verify the action's
    /// effect separately. Only a visible test can establish application routing.
    public func performKeyEquivalent(command character: Character) throws -> Bool {
        host?.remember("performKeyEquivalent")
        let stroke = try Stroke(character: character, command: true)
        return try offerShortcut { _ in stroke }
    }

    func offerShortcut(
        throughWindow shortcut: PreparedWindow.Shortcut? = nil, _ stroke: (Bool) -> Stroke
    ) throws -> Bool {
        let (host, node) = try pressTarget()
        guard let button = node.view as? NSButton, !(button is NSPopUpButton),
            item === button || item === button.cell, try !hasShortcutHandler(below: button)
        else {
            throw AppKitTestError(
                .unsupported, "Use a native button without interactive children or nested shortcut handlers.")
        }
        let key = button.keyEquivalent
        let modifiers = button.keyEquivalentModifierMask
        let mount = try host.context()
        let responder = shortcut == nil ? nil : mount.window.firstResponder
        let client = shortcut == nil ? nil : mount.focusedField
        let confirmTarget = try mount.localTargetCheck(for: button)
        let event = try stroke(host.arrowKeysIncludeNumericPad).event(.keyDown, in: mount.window)
        try shortcut?.requireButton(button, in: mount.root)
        try node.requirePress()
        try revalidatePress()
        func confirmShortcut() throws {
            // Sibling and window getters can change an already checked
            // binding. Finish the tree checks before confirming the route.
            try shortcut?.requireButton(button, in: mount.root)
            guard try !hasShortcutHandler(below: button, afterReadingLabels: revalidatePress),
                button.keyEquivalent == key,
                button.keyEquivalentModifierMask == modifiers
            else {
                throw AppKitTestError(.stale, "The button or its shortcut changed during validation.")
            }
            try node.recheckIdentity().requirePress()
            try confirmTarget()
            if shortcut != nil, mount.window.firstResponder !== responder || mount.focusedField !== client {
                throw AppKitTestError(.noFocus, "Focus changed before the window shortcut offer.")
            }
        }
        try confirmShortcut()
        return try host.deliver(validating: confirmShortcut) {
            if shortcut != nil { return mount.window.performKeyEquivalent(with: event) }
            return button.performKeyEquivalent(with: event)
        }
    }
}

// Some AppKit configurations draw a native button's title with a text
// field. Check behavior and ownership without naming implementation classes.
// The caller also checks the key handler and walks the label's descendants.
@MainActor
private func isPassiveButtonLabel(_ child: NSView, of receiver: NSView) -> Bool {
    guard let button = receiver as? NSButton, let label = child as? NSTextField,
        label.superview === button, let cell = label.cell as? NSTextFieldCell
    else { return false }
    return !label.isEditable && !label.isSelectable && !label.acceptsFirstResponder
        && !cell.isEditable && !cell.isSelectable && label.action == nil && label.target == nil
        && cell.action == nil && cell.target == nil && cell.controlView === label
        && label.cell === cell && label.superview === button
}

// NSView can offer a shortcut to its subviews. Passive drawing views are
// fine, but a nested control or handler can reach an unchecked destination.
@MainActor
func hasShortcutHandler(
    below view: NSView, afterReadingLabels recheck: () throws -> Void = {}
) rethrows -> Bool {
    let direct = view.subviews
    let controls = direct.compactMap { $0 as? NSControl }
    if !controls.isEmpty {
        for control in controls where !isPassiveButtonLabel(control, of: view) { return true }
        // A later label getter can make an earlier title interactive or
        // install a handler in another subtree. Revisit earlier controls,
        // recheck the button, then scan the whole current subtree.
        for control in controls.dropLast().reversed() where !isPassiveButtonLabel(control, of: view) {
            return true
        }
        try recheck()
        guard view.subviews.elementsEqual(direct, by: { $0 === $1 }) else { return true }
    }
    let selector = #selector(NSView.performKeyEquivalent(with:))
    let inherited = NSView.instanceMethod(for: selector)
    var pending = direct
    while let child = pending.popLast() {
        if child.method(for: selector) != inherited { return true }
        if child is NSControl && child.superview !== view { return true }
        pending.append(contentsOf: child.subviews)
    }
    return false
}

struct Stroke {
    let characters: String
    let charactersIgnoringModifiers: String
    let code: UInt16
    let flags: NSEvent.ModifierFlags

    @MainActor
    func event(_ type: NSEvent.EventType, in window: NSWindow) throws -> NSEvent {
        let number = window.windowNumber
        guard number > 0 else {
            throw AppKitTestError(
                .rejected, "Key events need a window number. Create the hidden window with defer: false.")
        }
        guard
            let event = NSEvent.keyEvent(
                with: type, location: .zero, modifierFlags: flags,
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: number,
                context: nil, characters: characters,
                charactersIgnoringModifiers: charactersIgnoringModifiers,
                isARepeat: false, keyCode: code
            )
        else {
            throw AppKitTestError(.rejected, "AppKit declined to construct a keyboard event.")
        }
        guard event.window === window else {
            throw AppKitTestError(.isolation, "The key event does not belong to the hosted window.")
        }
        return event
    }

    init(_ key: AppKitHost.Key, modifiers: NSEvent.ModifierFlags, includeNumericPad: Bool) {
        func string(_ special: NSEvent.SpecialKey) -> String { String(special.unicodeScalar) }
        let arrow: NSEvent.ModifierFlags = includeNumericPad ? [.function, .numericPad] : .function
        let metadata: NSEvent.ModifierFlags
        switch key {
        case .tab:
            let back = modifiers.contains(.shift)
            (characters, code, metadata) = (back ? "\u{19}" : "\t", 48, [])
        case .delete: (characters, code, metadata) = ("\u{7F}", 51, [])
        case .escape: (characters, code, metadata) = ("\u{1B}", 53, [])
        case .return: (characters, code, metadata) = ("\r", 36, [])
        case .leftArrow: (characters, code, metadata) = (string(.leftArrow), 123, arrow)
        case .rightArrow: (characters, code, metadata) = (string(.rightArrow), 124, arrow)
        case .upArrow: (characters, code, metadata) = (string(.upArrow), 126, arrow)
        case .downArrow: (characters, code, metadata) = (string(.downArrow), 125, arrow)
        case .home: (characters, code, metadata) = (string(.home), 115, .function)
        case .end: (characters, code, metadata) = (string(.end), 119, .function)
        case .forwardDelete: (characters, code, metadata) = (string(.deleteForward), 117, .function)
        }
        charactersIgnoringModifiers = characters
        flags = modifiers.union(metadata)
    }

    init(character: Character, command: Bool = false) throws {
        guard character.isASCII, let entry = Self.ansi[character] else {
            throw AppKitTestError(
                .unsupported,
                "Typing and Command shortcuts support printable US ASCII. Use insertText for Unicode commits."
            )
        }
        // With Command held, XCUITest sends the base US key in characters.
        // Shift still applies to charactersIgnoringModifiers, including symbols.
        // Ordinary typing has the shifted character in both fields.
        characters = String(command ? entry.base : character)
        charactersIgnoringModifiers = String(character)
        code = entry.code
        flags = command ? entry.flags.union(.command) : entry.flags
    }

    // Hardware key codes for a US ANSI keyboard, grouped by physical row.
    private typealias ANSIKey = (code: UInt16, flags: NSEvent.ModifierFlags, base: Character)
    private static let ansi: [Character: ANSIKey] = {
        let rows: [(String, String, [UInt16])] = [
            ("`1234567890-=", "~!@#$%^&*()_+", [50, 18, 19, 20, 21, 23, 22, 26, 28, 25, 29, 27, 24]),
            ("qwertyuiop[]\\", "QWERTYUIOP{}|", [12, 13, 14, 15, 17, 16, 32, 34, 31, 35, 33, 30, 42]),
            ("asdfghjkl;'", "ASDFGHJKL:\"", [0, 1, 2, 3, 5, 4, 38, 40, 37, 41, 39]),
            ("zxcvbnm,./", "ZXCVBNM<>?", [6, 7, 8, 9, 11, 45, 46, 43, 47, 44]),
        ]
        var keys: [Character: ANSIKey] = [" ": (49, [], " ")]
        for (plain, shifted, codes) in rows {
            for ((base, upper), code) in zip(zip(plain, shifted), codes) {
                keys[base] = (code, [], base)
                keys[upper] = (code, .shift, base)
            }
        }
        return keys
    }()
}
