import AppKit
import AppKitTesting
import Testing

@MainActor
struct ObservationTests {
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
        #expect(try host.getByRole(.textArea).value == nil)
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

private final class UnquietCheckbox: NSView {
    var trigger = false
    override func accessibilityValue() -> Any? {
        if trigger { window?.orderFront(nil) }
        return 1
    }
}
