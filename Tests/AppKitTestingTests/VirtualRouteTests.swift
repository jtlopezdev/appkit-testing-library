import AppKit
import AppKitTesting
import Testing

@MainActor
struct VirtualRouteTests {
    enum Link: CaseIterable { case view, cell, window, explicitWindow, groupWindow }

    @Test(arguments: Link.allCases, [false, true])
    func anActionTargetWithAForeignAccessibilityOwnerCannotReceiveAClick(
        _ link: Link, changesDuringValidation: Bool
    ) throws {
        let local = NSView()
        let foreign = NSView()
        let other = NSButton(title: "Unrelated", target: nil, action: nil)
        foreign.addSubview(other)
        let receiver = VirtualReceiver()
        let group = NSAccessibilityElement()
        let source = NSButton(
            checkboxWithTitle: "Send", target: receiver, action: #selector(VirtualReceiver.record))
        local.addSubview(source)
        let host = try AppKitHost(local)
        let second = try AppKitHost(foreign)
        defer {
            host.close()
            second.close()
        }
        let window = try #require(foreign.window)
        group.setAccessibilityParent(local)
        receiver.setAccessibilityParent(group)
        let cell = try #require(other.cell)
        let move: @MainActor () -> Void = {
            switch link {
            case .view: group.setAccessibilityParent(foreign)
            case .cell: group.setAccessibilityParent(cell)
            case .window: group.setAccessibilityParent(window)
            case .explicitWindow: receiver.setAccessibilityWindow(window)
            case .groupWindow: group.setAccessibilityWindow(window)
            }
        }
        let item = try host.byRole(.checkBox, name: "Send").exactlyOne()
        receiver.inspections = 0
        if changesDuringValidation {
            receiver.onInspect = move
        } else {
            move()
        }
        expectFailure(.isolation) { try item.press() }
        #expect(receiver.onInspect == nil)
        #expect(receiver.inspections == (changesDuringValidation ? 1 : 0))
        #expect(receiver.actions == 0)
        #expect(source.state == .off)
        try host.checkIsolation()
        try second.checkIsolation()
        withExtendedLifetime(group) {}
    }

    @Test(arguments: [false, true])
    func aVirtualButtonCannotKeepAConflictingWindow(_ onAncestor: Bool) throws {
        let local = NSView()
        let foreign = NSView()
        let host = try AppKitHost(local)
        let second = try AppKitHost(foreign)
        defer {
            host.close()
            second.close()
        }
        let group = NSAccessibilityElement()
        group.setAccessibilityParent(local)
        let button = VirtualReceiver()
        button.setAccessibilityParent(group)
        button.setAccessibilityRole(.button)
        button.setAccessibilityEnabled(true)
        button.setAccessibilityLabel("Archive")
        local.setAccessibilityChildren([button])
        let item = try host.byRole(.button, name: "Archive").exactlyOne()
        let owner = onAncestor ? group : button
        owner.setAccessibilityWindow(foreign.window)
        try #require(owner.accessibilityWindow() as? NSWindow === foreign.window)
        expectFailure(.stale) { try item.press() }
        #expect(try host.byRole(.button, name: "Archive").atMostOne() == nil)
        #expect(button.actions == 0)
        try host.checkIsolation()
        try second.checkIsolation()
        withExtendedLifetime(group) {}
    }

    @Test(arguments: Link.allCases)
    func aVirtualTargetInTheSameWindowReceivesOneClick(_ link: Link) throws {
        let receiver = VirtualReceiver()
        let source = NSButton(
            checkboxWithTitle: "Send", target: receiver, action: #selector(VirtualReceiver.record))
        let host = try AppKitHost(source)
        defer { host.close() }
        let window = try #require(source.window)
        let group = NSAccessibilityElement()
        group.setAccessibilityParent(source)
        receiver.setAccessibilityParent(group)
        switch link {
        case .view: receiver.setAccessibilityParent(source)
        case .cell:
            let cell = try #require(source.cell)
            group.setAccessibilityParent(cell)
        case .window: receiver.setAccessibilityParent(window)
        case .explicitWindow:
            receiver.setAccessibilityParent(nil)
            receiver.setAccessibilityWindow(window)
        case .groupWindow: group.setAccessibilityWindow(window)
        }
        try host.byRole(.checkBox).exactlyOne().press()
        #expect(source.state == .on)
        #expect(receiver.actions == 1)
        try host.checkIsolation()
        withExtendedLifetime(group) {}
    }

    enum Check: CaseIterable { case parent, window, cycle }

    @Test func aChildListInAnotherWindowCannotProveAnExplicitTargetIsLocal() throws {
        let receiver = VirtualReceiver()
        receiver.setAccessibilityRole(.button)
        receiver.setAccessibilityLabel("Remote")
        receiver.setAccessibilityEnabled(true)
        let source = NSButton(
            checkboxWithTitle: "Send", target: receiver, action: #selector(VirtualReceiver.record))
        let host = try AppKitHost(source)
        let foreign = NSView()
        foreign.setAccessibilityChildren([receiver])
        let second = try AppKitHost(foreign)
        defer {
            host.close()
            second.close()
        }
        try #require(receiver.accessibilityParent() == nil && receiver.accessibilityWindow() == nil)
        _ = try second.byRole(.button, name: "Remote").exactlyOne()
        #expect(try host.byRole(.button, name: "Remote").atMostOne() == nil)
        receiver.inspections = 0
        expectFailure(.unsupported) { try host.byRole(.checkBox).exactlyOne().press() }
        #expect(receiver.inspections == 0 && receiver.actions == 0)
        #expect(source.state == .off)
        try host.checkIsolation()
        try second.checkIsolation()
    }

    @Test(arguments: Check.allCases)
    func anUnverifiableRecipientCannotEvenReceiveTheSelectorProbe(_ check: Check) throws {
        let receiver = VirtualReceiver()
        let source = NSButton(
            checkboxWithTitle: "Send", target: receiver, action: #selector(VirtualReceiver.record))
        let host = try AppKitHost(source)
        defer { host.close() }
        receiver.setAccessibilityParent(check == .cycle ? receiver : source)
        defer { receiver.setAccessibilityParent(nil) }
        switch check {
        case .parent: receiver.denied = #selector(NSAccessibilityProtocol.accessibilityParent)
        case .window: receiver.denied = #selector(NSAccessibilityProtocol.accessibilityWindow)
        case .cycle: break
        }
        receiver.inspections = 0
        expectFailure(.unsupported) { try host.byRole(.checkBox).exactlyOne().press() }
        #expect(receiver.inspections == 0)
        #expect(receiver.actions == 0 && source.state == .off)
        #expect(receiver.windowReads == 0)
        try host.checkIsolation()
    }

    enum Redirection: CaseIterable { case view, cell, group }

    @Test(arguments: Redirection.allCases)
    func aWindowGetterCannotRedirectAnEarlierOwnerBeforeTheSelectorProbe(_ change: Redirection) throws {
        let receiver = VirtualReceiver()
        let source = NSButton(
            checkboxWithTitle: "Send", target: receiver, action: #selector(VirtualReceiver.record))
        let root = NSView()
        let owner = NSButton(title: "Owner", target: nil, action: nil)
        let foreign = NSView()
        root.addSubview(source)
        root.addSubview(owner)
        let host = try AppKitHost(root)
        let second = try AppKitHost(foreign)
        defer {
            host.close()
            second.close()
        }
        let group = NSAccessibilityElement()
        let cell = try #require(owner.cell)
        defer { cell.controlView = owner }
        group.setAccessibilityParent(change == .cell ? cell : owner)
        receiver.setAccessibilityParent(group)
        let item = try host.byRole(.checkBox).exactlyOne()
        receiver.inspections = 0
        receiver.afterWindow = {
            switch change {
            case .view: foreign.addSubview(owner)
            case .cell: cell.controlView = nil
            case .group: group.setAccessibilityParent(foreign)
            }
        }
        expectFailure(.stale) { try item.press() }
        #expect(receiver.afterWindow == nil)
        #expect(receiver.inspections == 0 && receiver.actions == 0)
        #expect(source.state == .off)
        try host.checkIsolation()
        try second.checkIsolation()
        withExtendedLifetime(group) {}
    }

    enum CellParent: CaseIterable {
        case local, foreign, foreignWindow, redirected, duringDeliveryCheck, unknownWindow, denied
    }

    @Test(arguments: CellParent.allCases)
    func aNativeCellCanNameADifferentAccessibilityContainer(_ parent: CellParent) throws {
        let receiver = VirtualReceiver()
        let source = NSButton(
            checkboxWithTitle: "Send", target: receiver, action: #selector(VirtualReceiver.record))
        let local = NSView()
        let owner = NSButton()
        let cell = ParentCell(textCell: "Owner")
        owner.cell = cell
        local.addSubview(source)
        local.addSubview(owner)
        let foreign = NSView()
        let host = try AppKitHost(local)
        let second = try AppKitHost(foreign)
        defer {
            receiver.setAccessibilityParent(nil)
            cell.setAccessibilityParent(nil)
            host.close()
            second.close()
        }
        let item = try host.byRole(.checkBox, name: "Send").exactlyOne()
        cell.setAccessibilityParent(local)
        receiver.setAccessibilityParent(cell)
        let window = try #require(local.window)
        receiver.setAccessibilityWindow(window)
        try #require(cell.controlView === owner)
        try #require(cell.accessibilityParent() as? NSView === local)
        receiver.inspections = 0
        switch parent {
        case .local: break
        case .foreign: cell.setAccessibilityParent(foreign)
        case .foreignWindow: cell.setAccessibilityParent(foreign.window)
        case .redirected:
            receiver.afterWindow = { cell.setAccessibilityParent(foreign) }
        case .duringDeliveryCheck:
            receiver.onInspect = {
                receiver.afterWindow = {
                    receiver.afterWindow = { cell.setAccessibilityParent(foreign) }
                }
            }
        case .unknownWindow: receiver.unknownWindow = true
        case .denied: cell.allowParent = false
        }
        switch parent {
        case .local:
            try item.press()
            #expect(receiver.actions == 1 && source.state == .on)
        case .foreign, .foreignWindow: expectFailure(.isolation) { try item.press() }
        case .redirected, .duringDeliveryCheck: expectFailure(.stale) { try item.press() }
        case .unknownWindow, .denied: expectFailure(.unsupported) { try item.press() }
        }
        if parent != .local {
            #expect(receiver.inspections == (parent == .duringDeliveryCheck ? 1 : 0))
            #expect(receiver.actions == 0)
            #expect(source.state == .off)
        }
        if parent == .redirected || parent == .duringDeliveryCheck {
            #expect(cell.accessibilityParent() as? NSView === foreign)
        }
        #expect(receiver.afterWindow == nil)
        #expect(cell.controlView === owner)
        try host.checkIsolation()
        try second.checkIsolation()
    }

    enum Redirect: CaseIterable { case cell, group, denyCell, denyChild, denyGroup }

    @Test(arguments: Redirect.allCases)
    func aChangedContainerStopsWindowLookupBeforeTheNextChild(_ change: Redirect) throws {
        let source = NSButton(checkboxWithTitle: "Send", target: nil, action: nil)
        let owner = NSButton()
        let cell = ParentCell(textCell: "Owner")
        owner.cell = cell
        let local = NSStackView(views: [source, owner])
        let foreign = NSView()
        let host = try AppKitHost(local)
        let other = try AppKitHost(foreign)
        let group = VirtualReceiver()
        let child = VirtualReceiver()
        defer {
            cell.setAccessibilityParent(nil)
            group.setAccessibilityParent(nil)
            child.setAccessibilityParent(nil)
            host.close()
            other.close()
        }
        let item = try host.byRole(.checkBox).exactlyOne()
        cell.setAccessibilityParent(local)
        group.setAccessibilityParent(cell)
        group.setAccessibilityWindow(local.window)
        child.setAccessibilityParent(group)
        // Record attempts, without asking AppKit to follow a changed link.
        child.interceptWindow = true
        source.target = child
        source.action = #selector(VirtualReceiver.record)
        child.inspections = 0
        child.windowReads = 0
        group.afterWindow = {
            switch change {
            case .cell: cell.setAccessibilityParent(foreign)
            case .group: group.setAccessibilityParent(foreign)
            case .denyCell: cell.allowParent = false
            case .denyChild: child.denied = #selector(NSAccessibilityProtocol.accessibilityWindow)
            case .denyGroup: group.denied = #selector(NSAccessibilityProtocol.accessibilityWindow)
            }
        }
        let moved = change == .cell || change == .group
        expectFailure(moved ? .stale : .unsupported) { try item.press() }
        #expect(group.afterWindow == nil)
        #expect(child.windowReads == 0)
        #expect(child.inspections == 0 && child.actions == 0)
        #expect(source.state == .off)
        try host.checkIsolation()
        try other.checkIsolation()
        withExtendedLifetime(group) {}
    }

    @Test(arguments: [false, true])
    func aParentReadCanInvalidateTheFirstWindowCheck(_ withdraw: Bool) throws {
        let source = NSButton(checkboxWithTitle: "Send", target: nil, action: nil)
        let receiver = VirtualReceiver()
        let foreign = NSView()
        let host = try AppKitHost(source)
        let other = try AppKitHost(foreign)
        defer {
            receiver.afterParent = nil
            host.close()
            other.close()
        }
        let item = try host.byRole(.checkBox).exactlyOne()
        receiver.setAccessibilityParent(source)
        receiver.interceptWindow = true
        source.target = receiver
        source.action = #selector(VirtualReceiver.record)
        receiver.inspections = 0
        receiver.windowReads = 0
        receiver.afterParent = {
            if withdraw {
                receiver.denied = #selector(NSAccessibilityProtocol.accessibilityWindow)
            } else {
                receiver.setAccessibilityParent(foreign)
            }
        }
        expectFailure(withdraw ? .unsupported : .stale) { try item.press() }
        #expect(receiver.afterParent == nil)
        #expect(receiver.windowReads == 0 && receiver.inspections == 0)
        #expect(receiver.actions == 0 && source.state == .off)
        try host.checkIsolation()
        try other.checkIsolation()
    }

    enum UnsafeParent: CaseIterable { case group, cell, window }

    @Test(arguments: UnsafeParent.allCases)
    func unsafeNativeWindowLookupsAreRefusedBeforeDispatch(_ parent: UnsafeParent) throws {
        let receiver = VirtualReceiver()
        // The real getter can spin forever for these three shapes. Count
        // attempts without ever invoking the inherited getter.
        receiver.interceptWindow = true
        let source = NSButton(
            checkboxWithTitle: "Send", target: receiver, action: #selector(VirtualReceiver.record))
        let host = try AppKitHost(source)
        defer { host.close() }
        let window = try #require(source.window)
        let cell = try #require(source.cell)
        let group = NSAccessibilityElement()
        let item = try host.byRole(.checkBox).exactlyOne()
        switch parent {
        case .group: receiver.setAccessibilityParent(group)
        case .cell:
            receiver.setAccessibilityParent(cell)
            cell.setAccessibilityParent(receiver)
        case .window:
            receiver.setAccessibilityParent(window)
            window.setAccessibilityParent(receiver)
        }
        defer {
            receiver.setAccessibilityParent(nil)
            cell.setAccessibilityParent(nil)
            window.setAccessibilityParent(nil)
        }
        receiver.inspections = 0
        expectFailure(.unsupported) { try item.press() }
        #expect(receiver.windowReads == 0 && receiver.inspections == 0)
        #expect(receiver.actions == 0 && source.state == .off)
        try host.checkIsolation()
        withExtendedLifetime(group) {}
    }

    @Test func anUnanchoredVirtualGroupPermitsInspectionButCannotAuthorizeANestedPress() throws {
        let local = NSView()
        let group = NSAccessibilityElement()
        let button = VirtualReceiver()
        button.interceptWindow = true
        button.setAccessibilityRole(.button)
        button.setAccessibilityEnabled(true)
        button.setAccessibilityLabel("Finish")
        button.setAccessibilityParent(group)
        local.setAccessibilityChildren([button])
        let host = try AppKitHost(local)
        defer { host.close() }
        let item = try host.byRole(.button, name: "Finish").exactlyOne()
        expectFailure(.unsupported) { try item.performAccessibilityPress() }
        #expect(button.windowReads == 0)
        #expect(button.actions == 0)
        group.setAccessibilityParent(local)
        button.interceptWindow = false
        try host.byRole(.button, name: "Finish").exactlyOne().performAccessibilityPress()
        #expect(button.actions == 1)
        try host.checkIsolation()
    }

    @Test func aSnapshotChecksEachListedWindowWithoutRepeatingAncestryForEverySibling() throws {
        let root = NSView()
        let groups = (0..<16).map { _ in VirtualReceiver() }
        let buttons = (0..<32).map { _ in VirtualReceiver() }
        var parent: any NSAccessibilityProtocol = root
        for group in groups {
            group.setAccessibilityRole(.group)
            group.setAccessibilityParent(parent)
            parent.setAccessibilityChildren([group])
            parent = group
        }
        parent.setAccessibilityChildren(buttons)
        for button in buttons {
            button.setAccessibilityRole(.button)
            button.setAccessibilityParent(parent)
        }
        let host = try AppKitHost(root)
        defer { host.close() }
        let items = groups + buttons
        for item in items { item.windowReads = 0 }
        var nodes = try host.snapshot()
        for _ in groups {
            let group = try #require(nodes.first)
            #expect(group.role == .group)
            nodes = group.children
        }
        #expect(nodes.count == buttons.count)
        // Discovery and the final ownership pass must both run. AppKit
        // itself walks parents when computing a virtual element's window.
        let reads = items.map(\.windowReads)
        #expect(reads.min() == 2)
        #expect(reads.reduce(0, +) == 2 * items.count)
        try host.checkIsolation()
    }

    @Test(arguments: [false, true])
    func aListedGroupChangingDuringItsChildsReadInvalidatesTheWholeObservation(_ snapshot: Bool) throws {
        let root = NSView()
        let foreign = NSView()
        let group = NSAccessibilityElement()
        group.setAccessibilityParent(root)
        group.setAccessibilityRole(.group)
        root.setAccessibilityChildren([group])
        let button = VirtualReceiver()
        button.setAccessibilityRole(.button)
        button.setAccessibilityLabel("Save")
        button.setAccessibilityEnabled(true)
        button.setAccessibilityParent(group)
        group.setAccessibilityChildren([button])
        let host = try AppKitHost(root)
        let second = try AppKitHost(foreign)
        defer {
            host.close()
            second.close()
        }
        let original = try host.byRole(.button, name: "Save").exactlyOne()
        button.afterWindow = { group.setAccessibilityWindow(foreign.window) }
        expectFailure(.stale) {
            if snapshot {
                _ = try host.snapshot()
            } else {
                try original.press()
            }
        }
        #expect(button.afterWindow == nil && button.actions == 0)
        #expect(try host.byRole(.button).atMostOne() == nil)
        try host.checkIsolation()
        try second.checkIsolation()
    }

    @Test(arguments: [false, true])
    func aRecipientCannotRedirectItsSourceDuringTheFinalWindowCheck(_ useCell: Bool) throws {
        let receiver = VirtualReceiver()
        let redirect = VirtualReceiver()
        let foreign = NSView()
        let button = NSButton(checkboxWithTitle: "Send", target: nil, action: nil)
        let toggle = NSSwitch()
        let source: NSControl = useCell ? button : toggle
        source.target = receiver
        source.action = #selector(VirtualReceiver.record)
        let host = try AppKitHost(source)
        let second = try AppKitHost(foreign)
        defer {
            host.close()
            second.close()
        }
        receiver.setAccessibilityParent(source)
        redirect.setAccessibilityParent(foreign)
        let item = try host.byRole(useCell ? .checkBox : .button).exactlyOne()
        let change: @MainActor () -> Void = { source.target = redirect }
        receiver.onInspect = {
            receiver.afterWindow = useCell ? { receiver.afterWindow = change } : change
        }
        expectFailure(.stale) { try item.press() }
        #expect(source.target === redirect)
        #expect(receiver.actions == 0 && redirect.actions == 0)
        #expect(button.state == .off && toggle.state == .off)
        try host.checkIsolation()
        try second.checkIsolation()
    }

    enum Route: CaseIterable { case shortcut, slider, text, tab, focus }

    @Test func aLateWindowCheckCannotHideTheSourceAndStillToggleIt() throws {
        let receiver = VirtualReceiver()
        let source = NSButton(
            checkboxWithTitle: "Send", target: receiver, action: #selector(VirtualReceiver.record))
        let root = NSView()
        root.addSubview(source)
        let host = try AppKitHost(root)
        defer { host.close() }
        receiver.setAccessibilityParent(root)
        let item = try host.byRole(.checkBox).exactlyOne()
        receiver.onInspect = {
            receiver.afterWindow = { receiver.afterWindow = { source.isHidden = true } }
        }
        expectFailure(.stale) { try item.press() }
        #expect(source.isHidden)
        #expect(receiver.actions == 0 && source.state == .off)
        try host.checkIsolation()
    }

    @Test func aRetainedVirtualButtonCannotFollowANewNativeOwnerInTheSameWindow() throws {
        let root = NSView()
        let first = NSView()
        let replacement = NSView()
        root.addSubview(first)
        root.addSubview(replacement)
        let button = VirtualReceiver()
        button.setAccessibilityRole(.button)
        button.setAccessibilityEnabled(true)
        button.setAccessibilityLabel("Archive")
        button.setAccessibilityParent(first)
        root.setAccessibilityChildren([button])
        let host = try AppKitHost(root)
        defer { host.close() }
        let archive = host.byRole(.button, name: "Archive")
        let original = try archive.exactlyOne()
        button.setAccessibilityParent(replacement)
        first.removeFromSuperview()
        expectFailure(.stale) { try original.press() }
        #expect(button.actions == 0)
        try archive.exactlyOne().press()
        #expect(button.actions == 1)
        try host.checkIsolation()
    }

    @Test func checkingTheFieldRecipientCannotRedirectAnAlreadyInspectedCancelButton() throws {
        let local = SearchReceiver()
        let foreign = SearchReceiver()
        let host = try AppKitHost(local)
        let second = try AppKitHost(foreign)
        defer {
            host.close()
            second.close()
        }
        let item = try local.begin(in: host)
        let editor = try #require(local.field.currentEditor())
        let cancel = try local.cancelButton()
        cancel.target = local
        cancel.action = #selector(SearchReceiver.cancel)
        let receiver = VirtualReceiver()
        receiver.setAccessibilityParent(local)
        local.field.target = receiver
        local.field.action = #selector(VirtualReceiver.record)
        receiver.onInspect = { receiver.afterWindow = { cancel.target = foreign } }
        expectFailure(.stale) { try host.pressKey(.escape) }
        #expect(cancel.target === foreign)
        #expect(receiver.actions == 0 && local.cancels == 0 && foreign.cancels == 0)
        #expect(editor.string == "abc" && local.field.currentEditor() === editor)
        #expect(try item.hasFocusNow())
        try host.checkIsolation()
        try second.checkIsolation()
    }

    @Test(arguments: [false, true])
    func aVirtualRecipientCannotRedirectAnEarlierKeyboardResponder(viaBinding: Bool) throws {
        let root = NSView()
        let source = KeyRelay()
        let relay = BindingRelay()
        let remote = KeyRelay()
        root.addSubview(source)
        root.addSubview(relay)
        let host = try AppKitHost(root)
        let second = try AppKitHost(remote)
        defer {
            host.close()
            second.close()
        }
        try #require(root.window?.makeFirstResponder(source) == true)
        let original = source.nextResponder
        defer { source.nextResponder = original }
        source.nextResponder = relay
        let receiver = VirtualReceiver()
        receiver.setAccessibilityParent(root)
        relay.target = receiver
        relay.action = #selector(VirtualReceiver.record)
        let redirect: @MainActor () -> Void = { source.nextResponder = remote }
        receiver.onInspect = {
            if viaBinding {
                relay.readTarget = redirect
            } else {
                receiver.afterWindow = redirect
            }
        }
        expectFailure(.stale) { try host.typePrintableASCII("a") }
        #expect(source.nextResponder === remote)
        #expect(receiver.actions == 0)
        #expect(source.keys == 0)
        #expect(remote.keys == 0)
        #expect(root.window?.firstResponder === source)
        try host.checkIsolation()
        try second.checkIsolation()
    }

    @Test(arguments: Route.allCases)
    func virtualTargetsAlsoGuardShortcutsAdjustmentsAndTheActiveField(_ route: Route) throws {
        let receiver = VirtualReceiver()
        let button = NSButton(title: "Save", target: receiver, action: #selector(VirtualReceiver.record))
        button.keyEquivalent = "\r"
        let slider = NSSlider(value: 2, minValue: 0, maxValue: 10, target: receiver, action: button.action)
        let field = NSTextField(string: "")
        let next = NSTextField(string: "")
        field.setAccessibilityLabel("Tag")
        next.setAccessibilityLabel("Notes")
        let root = NSStackView(views: [button, slider, field, next])
        let host = try AppKitHost(root)
        let foreign = NSView()
        let second = try AppKitHost(foreign)
        defer {
            host.close()
            second.close()
        }
        field.nextKeyView = next
        try host.byRole(.textField, name: "Tag").exactlyOne().focusForEditing()
        try host.typePrintableASCII("A")
        let editor = try #require(field.currentEditor())
        try #require(editor.string == "A")
        field.cell?.sendsActionOnEndEditing = true
        field.target = receiver
        field.action = button.action
        receiver.setAccessibilityParent(foreign)
        expectFailure(.isolation) {
            switch route {
            case .shortcut: _ = try host.byRole(.button).exactlyOne().performKeyEquivalent(.return)
            case .slider: try host.byRole(.slider).exactlyOne().requestAdjustment(.increment)
            case .text: try host.insertText("冬")
            case .tab: try host.pressKey(.tab)
            case .focus: try host.byRole(.textField, name: "Notes").exactlyOne().focusForEditing()
            }
        }
        #expect(receiver.actions == 0)
        #expect(slider.doubleValue == 2)
        #expect(editor.string == "A" && field.currentEditor() === editor)
        #expect(root.window?.firstResponder === editor)
        try host.checkIsolation()
        host.close()
        #expect(receiver.actions == 0)
        try second.checkIsolation()
    }
}

private final class BindingRelay: NSButton {
    var readTarget: (() -> Void)?
    override var target: AnyObject? {
        get {
            let result = super.target
            let callback = readTarget
            readTarget = nil
            callback?()
            return result
        }
        set { super.target = newValue }
    }
}

private final class KeyRelay: NSView {
    var keys = 0
    override var acceptsFirstResponder: Bool { true }
    override func keyDown(with event: NSEvent) {
        keys += 1
        if nextResponder is KeyRelay { super.keyDown(with: event) }
    }
}

private final class ParentCell: NSButtonCell {
    var allowParent = true
    override func isAccessibilitySelectorAllowed(_ selector: Selector) -> Bool {
        if !allowParent && selector == #selector(NSAccessibilityProtocol.accessibilityParent) {
            return false
        }
        return super.isAccessibilitySelectorAllowed(selector)
    }
}

private final class VirtualReceiver: NSAccessibilityElement {
    var actions = 0
    var inspections = 0
    var onInspect: (@MainActor () -> Void)?
    var denied: Selector?
    var windowReads = 0
    var interceptWindow = false
    var unknownWindow = false
    var afterParent: (@MainActor () -> Void)?
    var afterWindow: (@MainActor () -> Void)?

    override func isAccessibilitySelectorAllowed(_ selector: Selector) -> Bool {
        selector != denied && super.isAccessibilitySelectorAllowed(selector)
    }

    override func accessibilityParent() -> Any? {
        let result = super.accessibilityParent()
        let callback = afterParent
        afterParent = nil
        MainActor.assumeIsolated { callback?() }
        return result
    }

    override func accessibilityWindow() -> Any? {
        windowReads += 1
        if interceptWindow { return nil }
        if unknownWindow { return NSObject() }
        let result = super.accessibilityWindow()
        let callback = afterWindow
        afterWindow = nil
        MainActor.assumeIsolated { callback?() }
        return result
    }

    @objc func record(_ sender: NSControl) { actions += 1 }
    @objc func cancel(_ sender: Any) { actions += 1 }
    override func accessibilityPerformPress() -> Bool {
        actions += 1
        return true
    }

    nonisolated override func responds(to selector: Selector!) -> Bool {
        if selector == #selector(record) {
            inspections += 1
            let callback = onInspect
            onInspect = nil
            MainActor.assumeIsolated { callback?() }
        }
        return super.responds(to: selector)
    }
}

extension VirtualRouteTests {
    @Test(arguments: [false, true])
    func anEnabledCheckCannotMoveTheCommitRecipientToAnotherWindow(viaLaterTarget: Bool) throws {
        let field = RevalidatingField(string: "")
        let relay = NSButton()
        let root = NSView()
        field.frame = NSRect(x: 10, y: 20, width: 150, height: 32)
        root.addSubview(field)
        root.addSubview(relay)
        let host = try AppKitHost(root)
        let foreign = NSView()
        let second = try AppKitHost(foreign)
        defer {
            host.close()
            second.close()
        }
        let item = try host.byRole(.textField).exactlyOne()
        try item.focusForEditing()
        try host.typePrintableASCII("sample")
        let editor = try #require(field.currentEditor())
        let initial = editor.nextResponder
        defer { editor.nextResponder = initial }
        editor.nextResponder = relay
        let receiver = VirtualReceiver()
        receiver.setAccessibilityParent(root)
        field.target = receiver
        field.action = #selector(VirtualReceiver.record)
        let recipient = VirtualReceiver()
        recipient.setAccessibilityParent(root)
        relay.target = recipient
        relay.action = #selector(VirtualReceiver.record)
        let move: @MainActor () -> Void = { receiver.setAccessibilityParent(foreign) }
        receiver.onInspect = {
            field.whenEnabled = {
                if viaLaterTarget {
                    recipient.afterWindow = move
                } else {
                    move()
                }
            }
        }
        expectFailure(.isolation) { try host.pressKey(.return) }
        #expect(receiver.accessibilityParent() as? NSView === foreign)
        #expect(receiver.actions == 0)
        #expect(recipient.actions == 0)
        #expect(editor.string == "sample" && field.currentEditor() === editor)
        #expect(try item.hasFocusNow())
        try host.checkIsolation()
        try second.checkIsolation()
    }
}

extension VirtualRouteTests {
    @Test(arguments: [false, true])
    func aSearchTargetCannotMoveTheEarlierCancelRecipientAcrossWindows(virtual: Bool) throws {
        let local = SearchReceiver()
        let foreign = NSView()
        let host = try AppKitHost(local)
        let second = try AppKitHost(foreign)
        defer {
            host.close()
            second.close()
        }
        let item = try local.begin(in: host)
        let editor = try #require(local.field.currentEditor())
        let native = SearchReceiver()
        local.addSubview(native)
        let recipient = VirtualReceiver()
        recipient.setAccessibilityParent(local)
        let cancel = try local.cancelButton()
        if virtual {
            cancel.target = recipient
            cancel.action = #selector(VirtualReceiver.cancel)
        } else {
            cancel.target = native
            cancel.action = #selector(SearchReceiver.cancel)
        }
        let receiver = VirtualReceiver()
        receiver.setAccessibilityParent(local)
        local.field.target = receiver
        local.field.action = #selector(VirtualReceiver.record)
        var moved = false
        receiver.onInspect = {
            receiver.afterWindow = {
                receiver.afterWindow = {
                    moved = true
                    if virtual {
                        recipient.setAccessibilityWindow(foreign.window)
                    } else {
                        foreign.addSubview(native)
                    }
                }
            }
        }
        expectFailure(.isolation) { try host.pressKey(.escape) }
        #expect(moved)
        #expect(receiver.actions == 0)
        #expect(native.cancels == 0)
        #expect(recipient.actions == 0)
        #expect(editor.string == "abc" && local.field.currentEditor() === editor)
        #expect(try item.hasFocusNow())
        try host.checkIsolation()
        try second.checkIsolation()
    }
}

private final class RevalidatingField: NSTextField {
    var whenEnabled: (@MainActor () -> Void)?
    override func isAccessibilityEnabled() -> Bool {
        let enabled = super.isAccessibilityEnabled()
        let effect = whenEnabled
        whenEnabled = nil
        MainActor.assumeIsolated { effect?() }
        return enabled
    }
}
