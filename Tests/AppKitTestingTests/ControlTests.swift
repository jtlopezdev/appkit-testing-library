import AppKit
import AppKitTesting
import Testing

@MainActor
struct ControlTests {
    @Test func aCoveredFieldCannotTakeFocusWhenItsCenterIsRequired() throws {
        let root = NSView()
        let field = NSTextField(string: "")
        field.frame = NSRect(x: 20, y: 30, width: 130, height: 26)
        root.addSubview(field)
        let cover = NSView(frame: field.frame)
        root.addSubview(cover)
        let host = try AppKitHost(root)
        defer { host.close() }
        let match = try host.byRole(.textField).exactlyOne()
        let covered = try match.geometry
        #expect(covered.frame == field.frame)
        #expect(covered.visibleRect == field.frame)
        #expect(covered.centerHit != .target)
        expectFailure(.notHittable) { try match.focus(requiringCenterHit: true) }
        #expect(try !match.isFocused)
        #expect(field.currentEditor() == nil)
        cover.removeFromSuperview()
        #expect(try match.geometry.centerHit == .target)
        try match.focus(requiringCenterHit: true)
        #expect(try match.isFocused)
        #expect(try match.geometry.centerHit == .target)
        try host.typePrintableASCII("x")
        #expect(field.currentEditor()?.string == "x")
        #expect(covered.centerHit != .target)
    }

    @Test func aChildHitIsInconclusiveEvenInsideAStockSearchField() throws {
        let root = NSView()
        let field = NSSearchField(frame: NSRect(x: 24, y: 40, width: 250, height: 28))
        root.addSubview(field)
        let host = try AppKitHost(root)
        defer { host.close() }
        let match = try host.byRole(.textField, subrole: .searchField).exactlyOne()
        #expect(try match.geometry.centerHit != .missed)
        let overlay = NSView(frame: field.bounds)
        field.addSubview(overlay)
        let measurement = try match.geometry
        #expect(measurement.centerHit == .descendant)
        expectFailure(.notHittable) { try match.focus(requiringCenterHit: true) }
        #expect(try !match.isFocused)
        root.addSubview(NSView(frame: field.frame))
        #expect(try match.geometry.centerHit == .missed)
    }

    @Test func geometryUsesHostCoordinatesAndTracksClippingAndMovement() throws {
        let root = NSView()
        let clip = FlippedContainer(frame: NSRect(x: 50, y: 60, width: 140, height: 40))
        clip.clipsToBounds = true
        root.addSubview(clip)
        let field = NSTextField(string: "")
        field.frame = NSRect(x: 96, y: 4, width: 120, height: 26)
        clip.addSubview(field)
        let host = try AppKitHost(root)
        defer { host.close() }
        let item = try host.byRole(.textField).exactlyOne()
        let clipped = try item.geometry
        #expect(clipped.frame == NSRect(x: 146, y: 70, width: 120, height: 26))
        #expect(clipped.visibleRect == NSRect(x: 146, y: 70, width: 44, height: 26))
        #expect(clipped.centerHit != .target)
        expectFailure(.notHittable) { try item.focus(requiringCenterHit: true) }
        try item.focus()
        #expect(try item.isFocused)
        field.setFrameOrigin(NSPoint(x: 10, y: 4))
        let moved = try item.geometry
        #expect(moved.frame == NSRect(x: 60, y: 70, width: 120, height: 26))
        #expect(moved.visibleRect == moved.frame)
        #expect(moved.centerHit == .target)
        clip.isHidden = true
        expectFailure(.stale) { _ = try item.geometry }
    }

    @Test func geometryAndPressUseTheSameNativeCellTrackingArea() throws {
        let root = NSView()
        let pin = NSButton(checkboxWithTitle: "Pin", target: nil, action: nil)
        pin.frame = NSRect(x: 24, y: 98, width: 100, height: 26)
        root.addSubview(pin)
        let host = try AppKitHost(root)
        defer { host.close() }
        let match = try host.byRole(.checkBox, name: "Pin").exactlyOne()
        #expect(try match.geometry.centerHit != .target)
        expectFailure(.notHittable) { try match.press(requiringCenterHit: true) }
        #expect(pin.state == .off)
        pin.sizeToFit()
        #expect(try match.geometry.centerHit == .target)
        #expect(pin.state == .off)
    }

    @Test func aScrollViewportMovesTheTargetIntoReach() throws {
        let root = NSView()
        let scroll = NSScrollView(frame: NSRect(x: 16, y: 20, width: 200, height: 80))
        let document = NSView(frame: NSRect(x: 0, y: 0, width: 500, height: 80))
        let field = NSTextField(string: "")
        // The default viewport starts at the leading edge of the document.
        let mirrored = NSApplication.shared.userInterfaceLayoutDirection == .rightToLeft
        field.frame = NSRect(x: mirrored ? 60 : 320, y: 25, width: 120, height: 26)
        document.addSubview(field)
        scroll.documentView = document
        root.addSubview(scroll)
        let host = try AppKitHost(root)
        defer { host.close() }
        let item = try host.byRole(.textField).exactlyOne()
        let before = try item.geometry
        #expect(before.visibleRect == .zero)
        #expect(before.centerHit != .target)
        expectFailure(.notHittable) { try item.focus(requiringCenterHit: true) }
        #expect(scroll.contentView.bounds.origin == NSPoint(x: mirrored ? 300 : 0, y: 0))
        scroll.contentView.scroll(to: NSPoint(x: mirrored ? 20 : 280, y: 0))
        let after = try item.geometry
        #expect(after.frame == NSRect(x: 56, y: 45, width: 120, height: 26))
        #expect(after.visibleRect == after.frame)
        #expect(after.centerHit == .target)
        try item.focus(requiringCenterHit: true)
        #expect(try item.isFocused)
    }

    @Test func aVirtualButtonCannotBorrowItsParentsGeometry() throws {
        let root = NSView()
        let child = NSAccessibilityElement()
        child.setAccessibilityRole(.button)
        child.setAccessibilityParent(root)
        root.setAccessibilityChildren([child])
        let host = try AppKitHost(root)
        defer { host.close() }
        let button = try host.byRole(.button).exactlyOne()
        expectFailure(.unsupported) { _ = try button.geometry }
        expectFailure(.unsupported) { try button.focus() }
    }

    @Test func strictFocusChecksTheCustomResponderBeforeLeavingTheFieldEditor() throws {
        let root = NSView()
        let field = NSTextField(frame: NSRect(x: 20, y: 20, width: 140, height: 25))
        let terminal = TerminalSurface(frame: NSRect(x: 20, y: 80, width: 180, height: 80))
        terminal.setAccessibilityElement(true)
        terminal.setAccessibilityRole(.textArea)
        terminal.setAccessibilityLabel("Console")
        root.addSubview(field)
        root.addSubview(terminal)
        let cover = NSView(frame: terminal.frame)
        root.addSubview(cover)
        let host = try AppKitHost(root)
        defer { host.close() }
        let input = try host.byRole(.textField).exactlyOne()
        let console = try host.byRole(.textArea, name: "Console").exactlyOne()
        try input.focus()
        expectFailure(.notHittable) { try console.focus(requiringCenterHit: true) }
        #expect(try input.isFocused)
        cover.removeFromSuperview()
        try console.focus(requiringCenterHit: true)
        #expect(try !input.isFocused)
        #expect(try console.isFocused)
        #expect(!console.atLookup.isFocused)
        #expect(terminal.window?.firstResponder === terminal)
        try host.checkIsolation()
    }

    @Test func aCustomTextAreaReceivesInputThroughItsOwnResponder() throws {
        let terminal = TerminalSurface()
        terminal.setAccessibilityElement(true)
        terminal.setAccessibilityRole(.textArea)
        terminal.setAccessibilityLabel("Console")
        let host = try AppKitHost(terminal)
        defer { host.close() }
        let area = try host.byRole(.textArea, name: "Console").exactlyOne()
        #expect(area.atLookup.isEditable == nil)
        #expect(try area.geometry.centerHit == .target)
        try area.focus()
        #expect(terminal.window?.firstResponder === terminal)
        #expect(try area.isFocused)
        try host.typePrintableASCII("aa")
        #expect(terminal.downs == ["a", "a"])
        #expect(terminal.ups == ["a", "a"])
        try host.checkIsolation()
    }

    @Test func aRefusalAndAReadOnlyControlCannotBypassFocusChecks() throws {
        let terminal = TerminalSurface()
        terminal.setAccessibilityElement(true)
        terminal.setAccessibilityRole(.textArea)
        terminal.setAccessibilityEnabled(true)
        terminal.refuses = true
        let host = try AppKitHost(terminal)
        defer { host.close() }
        let area = try host.byRole(.textArea).exactlyOne()
        expectFailure(.rejected) { try area.focus() }
        #expect(try !area.isFocused)
        expectFailure(.noFocus) { try host.typePrintableASCII("a") }
        #expect(terminal.downs.isEmpty)
        host.close()
        expectFailure(.closed) { try area.focus() }
        let readOnly = NSTextView()
        readOnly.isEditable = false
        let other = try AppKitHost(readOnly)
        defer { other.close() }
        let view = try other.byRole(.textArea).exactlyOne()
        expectFailure(.disabled) { try view.focus() }
        #expect(try !view.isFocused)
    }

    @Test func aCustomButtonUsesItsOwnAccessibilityActionExactlyOnce() throws {
        let button = AccessibleButton()
        button.setAccessibilityElement(true)
        button.setAccessibilityRole(.button)
        button.setAccessibilityLabel("Clear")
        button.setAccessibilityEnabled(true)
        let host = try AppKitHost(button)
        defer { host.close() }
        let clear = try host.byRole(.button, name: "Clear").exactlyOne()
        expectFailure(.unsupported) { try clear.press() }
        #expect(button.presses == 0)
        try clear.performAccessibilityPress()
        #expect(button.presses == 1)
        #expect(try host.byRole(.button, name: "Clear").read().value == "1")
        button.accepts = false
        expectFailure(.rejected) { try clear.performAccessibilityPress() }
        #expect(button.presses == 2)
        #expect(try host.byRole(.button, name: "Clear").read().value == "2")
        button.setAccessibilityEnabled(false)
        expectFailure(.disabled) { try clear.performAccessibilityPress() }
        button.setAccessibilityEnabled(true)
        button.allowed = false
        expectFailure(.unsupported) { try clear.performAccessibilityPress() }
        button.setAccessibilityLabel("Remove")
        expectFailure(.stale) { try clear.performAccessibilityPress() }
        #expect(button.presses == 2)
        try host.checkIsolation()
    }

    @Test func aNativeButtonHasOnlyItsExistingActivationPath() throws {
        let pin = NSButton(checkboxWithTitle: "Pin", target: nil, action: nil)
        let host = try AppKitHost(pin)
        defer { host.close() }
        let check = try host.byRole(.checkBox).exactlyOne()
        expectFailure(.unsupported) { try check.performAccessibilityPress() }
        #expect(pin.state == .off)
        try check.press()
        #expect(pin.state == .on)
    }
}

private final class FlippedContainer: NSView {
    override var isFlipped: Bool { true }
}

private final class TerminalSurface: NSView {
    var downs: [String] = []
    var ups: [String] = []
    var refuses = false
    override var acceptsFirstResponder: Bool { true }
    override func becomeFirstResponder() -> Bool { !refuses && super.becomeFirstResponder() }
    override func keyDown(with event: NSEvent) { downs.append(event.characters ?? "") }
    override func keyUp(with event: NSEvent) { ups.append(event.characters ?? "") }
}

private final class AccessibleButton: NSView {
    var presses = 0
    var accepts = true
    var allowed = true
    override func accessibilityValue() -> Any? { String(presses) }
    override func isAccessibilitySelectorAllowed(_ selector: Selector) -> Bool {
        if selector == #selector(NSAccessibilityProtocol.accessibilityPerformPress) && !allowed {
            return false
        }
        return super.isAccessibilitySelectorAllowed(selector)
    }
    override func accessibilityPerformPress() -> Bool {
        presses += 1
        return accepts
    }
}
