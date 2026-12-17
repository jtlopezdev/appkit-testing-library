import AppKit
import AppKitTesting
import Testing

/// A split part number advances on the third digit, inside keyDown. Compare
/// the same keystrokes in separate editors through NSWindow's local routing.
/// Neither path posts events to the event queue.
@MainActor
struct FieldHandoffTests {
    @Test(arguments: [false, true])
    func aTypingBurstCanChangeClientsBeforeKeyUp(_ shared: Bool) throws {
        let direct = try Entry(shared: shared)
        let routed = try Entry(shared: shared)
        defer {
            direct.close()
            routed.close()
        }
        func verify(_ prefix: String, _ suffix: String, _ focused: String, _ selection: NSRange) throws {
            for item in [direct, routed] {
                let first = try item.host.byRole(.textField, name: "Prefix").exactlyOne()
                let second = try item.host.byRole(.textField, name: "Suffix").exactlyOne()
                #expect(first.atLookup.value == prefix && second.atLookup.value == suffix)
                #expect(first.atLookup.isFocused == (focused == "P"))
                #expect(second.atLookup.isFocused == (focused == "S"))
                let current = focused == "P" ? first : second
                #expect(try current.textSelection.range == selection)
                #expect(item.form.active?.selectedRange() == selection)
                #expect(item.form.advances == 1)
                try item.host.checkIsolation()
            }
            #expect(direct.form.events == routed.form.events)
            #expect(direct.form.changes == routed.form.changes)
            #expect(direct.form.commits == routed.form.commits)
        }
        // The independent path spells out the US key codes and flags.
        try direct.host.typePrintableASCII("1234")
        try routed.key("1", code: 18)
        try routed.key("2", code: 19)
        try routed.key("3", code: 20)
        try routed.key("4", code: 21)
        try verify("123", "4", "S", NSRange(location: 1, length: 0))
        #expect(direct.form.changes == ["P1", "P12", "P123", "S4"])
        #expect(direct.form.commits == ["P123"])
        #expect(direct.form.events == ["PD18", "PU18", "PD19", "PU19", "PD20", "SU20", "SD21", "SU21"])

        try direct.host.pressKey(.tab, modifiers: .shift)
        try routed.key("\u{19}", code: 48, flags: .shift)
        try verify("123", "4", "P", NSRange(location: 0, length: 3))
        #expect(direct.form.commits == ["P123", "S4"])
        try direct.host.typePrintableASCII("9")
        try routed.key("9", code: 25)
        try verify("9", "4", "P", NSRange(location: 1, length: 0))
        try direct.host.pressKey(.tab)
        try routed.key("\t", code: 48)
        try verify("9", "4", "S", NSRange(location: 0, length: 1))
        #expect(direct.form.commits == ["P123", "S4", "P9"])
        try direct.host.typePrintableASCII("7")
        try routed.key("7", code: 26)
        try verify("9", "7", "S", NSRange(location: 1, length: 0))
        #expect(direct.form.changes == ["P1", "P12", "P123", "S4", "P9", "S7"])
    }
}

@MainActor
private struct Entry {
    let host: AppKitHost
    let form: PartForm
    let window: NSWindow

    init(shared: Bool) throws {
        let content = PartForm()
        form = content
        content.install(shared: shared)
        host = try AppKitHost(content)
        window = try #require(content.window)
        window.delegate = content
        try #require(window.makeFirstResponder(content.prefix))
        try #require(content.active?.selectedRange() == NSRange(location: 0, length: 2))
        try host.checkIsolation()
    }

    func close() {
        window.delegate = nil
        host.close()
    }

    func key(_ text: String, code: UInt16, flags: NSEvent.ModifierFlags = []) throws {
        for phase in [NSEvent.EventType.keyDown, .keyUp] {
            try host.checkIsolation()
            let event = try #require(
                NSEvent.keyEvent(
                    with: phase, location: .zero, modifierFlags: flags,
                    timestamp: ProcessInfo.processInfo.systemUptime,
                    windowNumber: window.windowNumber, context: nil, characters: text,
                    charactersIgnoringModifiers: text,
                    isARepeat: false, keyCode: code))
            try #require(event.window === window && window.firstResponder === form.active)
            window.sendEvent(event)
            try host.checkIsolation()
        }
    }
}

private final class PartForm: NSView, NSWindowDelegate, NSTextFieldDelegate {
    let prefix = NSTextField(string: "00")
    let suffix = NSTextField(string: "00")
    private let first = PartEditor()
    private let second = PartEditor()
    private var shared = true
    var events: [String] = []
    var changes: [String] = []
    var commits: [String] = []
    var advances = 0

    var active: NSTextView? { (prefix.currentEditor() ?? suffix.currentEditor()) as? NSTextView }

    func install(shared: Bool) {
        self.shared = shared
        for (field, label, x) in [(prefix, "Prefix", 12), (suffix, "Suffix", 156)] {
            field.frame = NSRect(x: x, y: 64, width: 120, height: 26)
            field.setAccessibilityLabel(label)
            field.delegate = self
            field.target = self
            field.action = #selector(commit(_:))
            field.cell?.sendsActionOnEndEditing = true
            addSubview(field)
        }
        prefix.nextKeyView = suffix
        suffix.nextKeyView = prefix
        for editor in [first, second] {
            editor.isFieldEditor = true
            editor.owner = self
        }
    }

    func windowWillReturnFieldEditor(_ sender: NSWindow, to client: Any?) -> Any? {
        if client as? NSTextField === suffix { return shared ? first : second }
        return client as? NSTextField === prefix ? first : nil
    }

    @objc private func commit(_ field: NSTextField) {
        commits.append((field === prefix ? "P" : "S") + field.stringValue)
    }

    func controlTextDidChange(_ notification: Notification) {
        guard let field = notification.object as? NSTextField, let text = field.currentEditor()?.string else {
            return
        }
        changes.append((field === prefix ? "P" : "S") + text)
        if field === prefix && text.count == 3 {
            advances += 1
            window?.makeFirstResponder(suffix)
        }
    }
}

private final class PartEditor: NSTextView {
    weak var owner: PartForm?

    override func keyDown(with event: NSEvent) {
        record("D", event)
        super.keyDown(with: event)
    }

    override func keyUp(with event: NSEvent) {
        record("U", event)
        super.keyUp(with: event)
    }

    private func record(_ phase: String, _ event: NSEvent) {
        guard let owner else { return }
        let field =
            owner.prefix.currentEditor() === self ? "P" : (owner.suffix.currentEditor() === self ? "S" : "?")
        owner.events.append("\(field)\(phase)\(event.keyCode)")
    }
}
