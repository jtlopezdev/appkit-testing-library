import AppKit
import AppKitTesting
import Testing

@MainActor
struct CustomActionTests {
    @Test func aReplacedOrNewlyAmbiguousViewCannotSupplyAnotherButtonsActions() throws {
        for duringRead in [false, true] {
            let root = NSView()
            let original = ActionView()
            root.addSubview(original)
            let host = try AppKitHost(root)
            defer { host.close() }
            let note = try host.byRole(.button, name: "Note").exactlyOne()
            let replacement = ActionView()
            if duringRead {
                original.onRead = { root.addSubview(replacement) }
                expectFailure(.ambiguous) { _ = try note.customActionNames() }
                #expect(original.reads == 1)
            } else {
                original.onPermission = { [weak original] in
                    original?.removeFromSuperview()
                    root.addSubview(replacement)
                }
                expectFailure(.stale) { _ = try note.customActionNames() }
                #expect(original.reads == 0)
            }
            #expect(replacement.reads == 0)
            try host.checkIsolation()
        }
    }

    @Test func revokingActionAccessDuringTheGetterCannotProduceAnEmptyList() throws {
        let view = ActionView()
        let host = try AppKitHost(view)
        defer { host.close() }
        let note = try host.byRole(.button, name: "Note").exactlyOne()
        view.onRead = { [weak view] in view?.deniesRead = true }
        expectFailure(.unsupported) { _ = try note.customActionNames() }
        #expect(view.reads == 1)
        try host.checkIsolation()
    }

    @Test func disabledButtonsStillAdvertiseActionsWithoutRunningThem() throws {
        let button = NSButton(title: "Note", target: nil, action: nil)
        button.isEnabled = false
        let target = ActionTarget()
        let archive = NSAccessibilityCustomAction(name: "Archive") {
            target.attempts += 1
            return false
        }
        let pin = NSAccessibilityCustomAction(
            name: "Pin", target: target, selector: #selector(ActionTarget.pin))
        let exposed = try #require(
            NSAccessibility.unignoredDescendant(of: button) as? any NSAccessibilityProtocol)
        exposed.setAccessibilityCustomActions([archive, pin])
        let host = try AppKitHost(button)
        defer { host.close() }
        let note = try host.byRole(.button, name: "Note").exactlyOne()
        #expect(!note.atLookup.isEnabled)
        #expect(try note.customActionNames() == ["Archive", "Pin"])
        #expect(target.attempts == 0)
        exposed.setAccessibilityCustomActions(nil)
        #expect(try note.customActionNames().isEmpty)
        #expect(target.attempts == 0)
    }

    @Test func namesComeOnlyFromTheExposedCellAndRespectItsOwner() throws {
        let button = ProtectedActionButton(title: "Note", target: nil, action: nil)
        let cell = try #require(button.cell)
        let ownerAction = NSAccessibilityCustomAction(name: "Decoy", handler: nil)
        button.setAccessibilityCustomActions([ownerAction])
        let host = try AppKitHost(button)
        defer { host.close() }
        let note = try host.byRole(.button, name: "Note").exactlyOne()
        #expect(NSAccessibility.unignoredDescendant(of: button) as AnyObject? === cell)
        #expect(try note.customActionNames().isEmpty)
        cell.setAccessibilityCustomActions([NSAccessibilityCustomAction(name: "Open", handler: nil)])
        #expect(try note.customActionNames() == ["Open"])
        button.deniesRead = true
        expectFailure(.unsupported) { _ = try note.customActionNames() }
    }

    @Test func aVirtualChildPreservesDuplicateNamesAndOrder() throws {
        let root = NSView()
        let item = NSAccessibilityElement()
        item.setAccessibilityParent(root)
        item.setAccessibilityRole(.button)
        item.setAccessibilityLabel("Note")
        item.setAccessibilityCustomActions(
            ["Pin", "Archive", "Pin"].map { NSAccessibilityCustomAction(name: $0, handler: nil) })
        root.setAccessibilityChildren([item])
        let host = try AppKitHost(root)
        defer { host.close() }
        let note = try host.byRole(.button, name: "Note").exactlyOne()
        #expect(try note.customActionNames() == ["Pin", "Archive", "Pin"])
    }

    @Test func aRefusedReadIsNotAnEmptyList() throws {
        let view = ActionView()
        let host = try AppKitHost(view)
        defer { host.close() }
        let note = try host.byRole(.button, name: "Note").exactlyOne()
        view.deniesRead = true
        expectFailure(.unsupported) { _ = try note.customActionNames() }
        #expect(view.reads == 0)
    }

    @Test func aMatchMustRemainUniqueAndAttached() throws {
        let root = NSView()
        let first = ActionView()
        root.addSubview(first)
        let host = try AppKitHost(root)
        defer { host.close() }
        let note = try host.byRole(.button, name: "Note").exactlyOne()
        let replacement = ActionView()
        root.addSubview(replacement)
        expectFailure(.ambiguous) { _ = try note.customActionNames() }
        first.removeFromSuperview()
        expectFailure(.stale) { _ = try note.customActionNames() }
        host.close()
        expectFailure(.closed) { _ = try note.customActionNames() }
        #expect(first.reads == 0)
        #expect(replacement.reads == 0)
    }

    @Test func attemptedPresentationDuringThePermissionCheckStopsTheRead() throws {
        for denied in [false, true] {
            let view = ActionView()
            let host = try AppKitHost(view)
            defer { host.close() }
            let note = try host.byRole(.button, name: "Note").exactlyOne()
            view.deniesRead = denied
            view.presentsOnPermissionCheck = true
            expectFailure(.isolation) { _ = try note.customActionNames() }
            #expect(view.reads == 0)
            #expect(view.window?.isVisible == false)
        }
    }

    @Test func aGetterCannotPresentTheFixture() throws {
        let view = ActionView()
        let host = try AppKitHost(view)
        defer { host.close() }
        let note = try host.byRole(.button, name: "Note").exactlyOne()
        view.presentsOnRead = true
        expectFailure(.isolation) { _ = try note.customActionNames() }
        #expect(view.reads == 1)
        #expect(view.window?.isVisible == false)
    }
}

@MainActor
private final class ActionTarget: NSObject {
    var attempts = 0
    @objc func pin(_ action: NSAccessibilityCustomAction) -> Bool {
        attempts += 1
        return true
    }
}

private final class ProtectedActionButton: NSButton {
    var deniesRead = false
    override func isAccessibilitySelectorAllowed(_ selector: Selector) -> Bool {
        if selector == #selector(NSAccessibilityProtocol.accessibilityCustomActions), deniesRead {
            return false
        }
        return super.isAccessibilitySelectorAllowed(selector)
    }
}

private final class ActionView: NSView {
    var onPermission: (() -> Void)?
    var onRead: (() -> Void)?
    var deniesRead = false
    var presentsOnPermissionCheck = false
    var presentsOnRead = false
    var reads = 0

    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .button }
    override func accessibilityLabel() -> String? { "Note" }
    override func isAccessibilitySelectorAllowed(_ selector: Selector) -> Bool {
        if selector == #selector(NSAccessibilityProtocol.accessibilityCustomActions) {
            if presentsOnPermissionCheck { window?.orderFront(nil) }
            let change = onPermission
            onPermission = nil
            change?()
            return !deniesRead
        }
        return super.isAccessibilitySelectorAllowed(selector)
    }

    override func accessibilityCustomActions() -> [NSAccessibilityCustomAction]? {
        reads += 1
        let change = onRead
        onRead = nil
        change?()
        if presentsOnRead { window?.orderFront(nil) }
        return nil
    }
}
