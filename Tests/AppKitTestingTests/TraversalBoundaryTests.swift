import AppKit
import AppKitTesting
import Testing

@MainActor
struct TraversalBoundaryTests {
    @Test func anIgnoredOpaqueTableCannotCollapseIntoACompleteEmptyTree() throws {
        let host = try AppKitHost(IgnoredTable())
        defer { host.close() }
        expectFailure(.unsupported) { try host.requireCompleteTree() }
        expectFailure(.unsupported) { _ = try host.queryByRole(.row) }
    }

    @Test func aReusedCellCannotTransferAPendingPressToANewOwner() throws {
        let root = NSView()
        let original = NSButton(checkboxWithTitle: "Pin", target: nil, action: nil)
        root.addSubview(original)
        let host = try AppKitHost(root)
        defer { host.close() }
        let handle = try host.getByRole(.checkBox, name: "Pin")
        let cell = try #require(original.cell)
        let replacement = NSButton(checkboxWithTitle: "Pin", target: nil, action: nil)
        original.removeFromSuperview()
        original.cell = NSButtonCell(textCell: "Retired")
        replacement.cell = cell
        root.addSubview(replacement)
        let fresh = try host.getByRole(.checkBox, name: "Pin")
        try #require(cell.controlView === replacement)
        expectFailure(.stale) { try handle.press() }
        #expect(replacement.state == .off)
        try fresh.press()
        #expect(replacement.state == .on)
    }

    @Test func deniedChildrenAreNeverReadOrInterpretedAsAnEmptyTree() throws {
        let root = DenyingGroup()
        root.setAccessibilityElement(true)
        root.setAccessibilityRole(.group)
        let host = try AppKitHost(root)
        defer { host.close() }
        root.reads = 0
        root.refusing = true
        expectFailure(.unsupported) { _ = try host.queryByRole(.button) }
        #expect(root.reads == 0)
    }

    @Test func aVirtualChildReparentedToAnotherHostCannotFire() throws {
        let local = NSView()
        let foreign = NSView()
        let first = try AppKitHost(local)
        let second = try AppKitHost(foreign)
        defer {
            first.close()
            second.close()
        }
        let parent = NSAccessibilityElement()
        parent.setAccessibilityRole(.group)
        parent.setAccessibilityParent(local)
        let action = VirtualAction()
        action.setAccessibilityRole(.button)
        action.setAccessibilityLabel("Apply")
        action.setAccessibilityEnabled(true)
        action.setAccessibilityParent(parent)
        local.setAccessibilityChildren([action])
        let match = try first.getByRole(.button)
        try match.press()
        #expect(action.presses == 1)
        parent.setAccessibilityParent(foreign)
        expectFailure(.stale) { try match.press() }
        #expect(try first.queryByRole(.button) == nil)
        #expect(action.presses == 1)
    }

    @Test func deniedAndCyclicVirtualParentsDoNotPermitAnAction() throws {
        let root = NSView()
        let action = VirtualAction()
        action.setAccessibilityRole(.button)
        action.setAccessibilityEnabled(true)
        action.setAccessibilityParent(root)
        root.setAccessibilityChildren([action])
        let host = try AppKitHost(root)
        defer { host.close() }
        let match = try host.getByRole(.button)
        action.denyParent = true
        expectFailure(.unsupported) { try match.press() }
        action.denyParent = false
        action.setAccessibilityParent(action)
        defer { action.setAccessibilityParent(nil) }
        expectFailure(.unsupported) { try match.press() }
        #expect(action.presses == 0)
    }
}

private final class IgnoredTable: NSTableView {
    override func isAccessibilityElement() -> Bool { false }
    override func accessibilityChildren() -> [Any]? { [NSObject()] }
}

private final class DenyingGroup: NSView {
    var refusing = false
    var reads = 0

    override func isAccessibilitySelectorAllowed(_ selector: Selector) -> Bool {
        if refusing && selector == #selector(NSAccessibilityProtocol.accessibilityChildren) { return false }
        return super.isAccessibilitySelectorAllowed(selector)
    }

    override func accessibilityChildren() -> [Any]? {
        reads += 1
        return []
    }
}

private final class VirtualAction: NSAccessibilityElement {
    var presses = 0
    var denyParent = false

    override func isAccessibilitySelectorAllowed(_ selector: Selector) -> Bool {
        if denyParent && selector == #selector(NSAccessibilityProtocol.accessibilityParent) { return false }
        return super.isAccessibilitySelectorAllowed(selector)
    }

    override func accessibilityPerformPress() -> Bool {
        presses += 1
        return true
    }
}
