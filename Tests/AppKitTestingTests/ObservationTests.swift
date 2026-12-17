import AppKit
import AppKitTesting
import Testing

@MainActor
struct ObservationTests {
    @Test(arguments: [false, true])
    func closingDuringAValueReadTakesPriorityOverStaleOwnership(_ missing: Bool) throws {
        let box = ClosingCheckbox()
        box.setAccessibilityElement(true)
        box.setAccessibilityRole(.checkBox)
        let host = try AppKitHost(box)
        defer { host.close() }
        box.onValue = { [weak host] in host?.close() }
        expectFailure(.closed) {
            _ = try host.byRole(missing ? .button : .checkBox).exactlyOne()
        }
        #expect(box.window == nil)
    }

    @Test(arguments: [false, true])
    func movingACheckboxWhileReadingItsStateCannotPublishAStaleSnapshot(_ dump: Bool) throws {
        let root = NSView()
        let second = NSView()
        let box = MovingCheckbox()
        box.setAccessibilityElement(true)
        box.setAccessibilityRole(.checkBox)
        root.addSubview(box)
        root.setAccessibilityChildren([box])
        let host = try AppKitHost(root)
        let other = try AppKitHost(second)
        defer {
            host.close()
            other.close()
        }
        #expect(try host.byRole(.checkBox).read().checkState == .off)
        box.destination = second
        expectFailure(.stale) {
            if dump { _ = try host.debugTree() } else { _ = try host.snapshot() }
        }
        #expect(box.window === second.window)
        try host.checkIsolation()
        try other.checkIsolation()
    }

    @Test func aRawFieldEditorCannotBypassItsOwnersValuePolicy() throws {
        let root = NSView()
        let editor = NSTextView()
        editor.isFieldEditor = true
        editor.string = "private"
        editor.setAccessibilityElement(true)
        editor.setAccessibilityRole(.textArea)
        root.addSubview(editor)
        root.setAccessibilityChildren([editor])
        let host = try AppKitHost(root)
        defer { host.close() }
        #expect(try host.byRole(.textArea).read().value == nil)
    }

    @Test func reportingStateChecksIsolationAfterTheLastGetter() throws {
        for snapshot in [false, true] {
            let view = NSView()
            let box = UnquietCheckbox()
            box.setAccessibilityElement(true)
            box.setAccessibilityRole(.checkBox)
            view.addSubview(box)
            view.setAccessibilityChildren([box])
            let host = try AppKitHost(view)
            defer { host.close() }
            box.trigger = true
            expectFailure(.isolation) {
                if snapshot { _ = try host.snapshot() } else { _ = try host.debugTree() }
            }
        }
    }
}

private final class ClosingCheckbox: NSView {
    var onValue: (() -> Void)?
    override func accessibilityValue() -> Any? {
        onValue?()
        return 1
    }
}

private final class MovingCheckbox: NSView {
    weak var destination: NSView?
    override func accessibilityValue() -> Any? {
        if let destination {
            self.destination = nil
            destination.addSubview(self)
            return 1
        }
        return 0
    }
}

private final class UnquietCheckbox: NSView {
    var trigger = false
    override func accessibilityValue() -> Any? {
        if trigger { window?.orderFront(nil) }
        return 1
    }
}
