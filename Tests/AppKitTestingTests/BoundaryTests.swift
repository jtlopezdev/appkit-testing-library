import AppKit
import AppKitTesting
import Testing

@MainActor
struct BoundaryTests {
    @Test func aRetainedHandleCannotKeepAHostAliveOrActAfterTeardown() throws {
        let check = NSButton(checkboxWithTitle: "Flag", target: nil, action: nil)
        let handle = try detachedHandle(check)
        #expect(check.window == nil)
        expectFailure(.closed) { try handle.press() }
        #expect(check.state == .off)
    }

    private func detachedHandle(_ button: NSButton) throws -> Element {
        let host = try AppKitHost(button)
        return try host.byRole(.checkBox, name: "Flag").exactlyOne()
    }

    @Test func aBorrowedWindowWithoutContentCannotBeQueried() {
        let window = makeWindow()
        defer { window.close() }
        window.contentView = nil
        expectFailure(.invalidHost) { _ = try AppKitHost(window: window) }
    }

    @Test func aVirtualButtonCannotClaimNativeHitTestingOrKeyboardFocus() throws {
        let root = NSView()
        let child = NSAccessibilityElement()
        child.setAccessibilityRole(.button)
        child.setAccessibilityLabel("Confirm")
        child.setAccessibilityEnabled(true)
        child.setAccessibilityParent(root)
        root.setAccessibilityChildren([child])
        let host = try AppKitHost(root)
        defer { host.close() }
        let confirm = try host.byRole(.button, name: "Confirm").exactlyOne()
        #expect(try !confirm.hasFocusNow())
        expectFailure(.unsupported) { try confirm.press(requiringCenterHit: true) }
    }

    @Test func anArbitraryViewWithAButtonRoleDoesNotGainAnInventedAction() throws {
        let view = NSView()
        view.setAccessibilityElement(true)
        view.setAccessibilityEnabled(true)
        view.setAccessibilityRole(.button)
        view.setAccessibilityLabel("Custom")
        let host = try AppKitHost(view)
        defer { host.close() }
        expectFailure(.unsupported) { try host.byRole(.button, name: "Custom").exactlyOne().press() }
    }

    @Test func aForeignControlCannotEnterTheTreeViaItsCell() throws {
        let root = NSView()
        let unrelated = NSButton(title: "Unrelated", target: nil, action: nil)
        let cell = try #require(unrelated.cell)
        root.setAccessibilityChildren([cell])
        let host = try AppKitHost(root)
        defer { host.close() }
        #expect(try host.byRole(.button).atMostOne() == nil)
        #expect(try host.debugTree().contains("empty"))
    }

    @Test func anUnboundedVirtualHierarchyFailsInsteadOfReturningFalseAbsence() throws {
        let view = NSView()
        let elements = (0..<130).map { _ in NSAccessibilityElement() }
        for (parent, child) in zip(elements, elements.dropFirst()) {
            parent.setAccessibilityRole(.group)
            parent.setAccessibilityChildren([child])
        }
        view.setAccessibilityChildren([elements[0]])
        let host = try AppKitHost(view)
        defer { host.close() }
        expectFailure(.unsupported) { _ = try host.byRole(.button).atMostOne() }
    }

    @Test func aKeyThatEndsEditingCannotSendFurtherTextWithoutFocus() throws {
        let view = EndingResponder()
        let host = try AppKitHost(view)
        defer { host.close() }
        let window = try #require(view.window)
        try #require(window.makeFirstResponder(view))
        try host.typePrintableASCII("a")
        #expect(window.firstResponder === window)
        expectFailure(.noFocus) { try host.typePrintableASCII("b") }
        #expect(view.downs == ["a"])
        #expect(view.ups.isEmpty)
    }
}

private final class EndingResponder: NSView {
    var downs: [String] = []
    var ups: [String] = []
    override var acceptsFirstResponder: Bool { true }

    override func keyDown(with event: NSEvent) {
        downs.append(event.characters ?? "")
        window?.makeFirstResponder(nil)
    }

    override func keyUp(with event: NSEvent) {
        ups.append(event.characters ?? "")
    }
}
