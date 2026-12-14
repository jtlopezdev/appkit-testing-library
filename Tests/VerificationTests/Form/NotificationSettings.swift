import AppKit

/// A real NSSwitch, a discrete slider and a double-click preview with an
/// independent accessibility action. The warning arrives after the action.
@MainActor
final class NotificationSettings: NSViewController {
    static let size = NSSize(width: 480, height: 424)

    private let fault: Fault
    private let alerts = NSSwitch()
    private let level = NSSlider(value: 5, minValue: 0, maxValue: 10, target: nil, action: nil)
    private let changes = NSTextField(labelWithString: "Unchanged")
    private let result = NSTextField(labelWithString: "No preview")
    private let validation = NSTextField(labelWithString: "Unchecked")
    private let warning = NSTextField(labelWithString: "Preview unavailable")
    private let route = NSTextField(labelWithString: "Press 0, double 0")
    private let digest = DigestButton(checkboxWithTitle: "Email", target: nil, action: nil)
    private let native = DigestStatus(labelWithString: "Off")
    private let saved = NSTextField(labelWithString: "Saved off, writes 0")
    private var emailEnabled = false
    private var writes = 0
    private var edits = 0
    private var previews = 0
    private var pending: Task<Void, Never>?

    init(fault: Fault) {
        self.fault = fault
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { nil }

    deinit { pending?.cancel() }

    override func loadView() {
        let root = NSView(frame: NSRect(origin: .zero, size: Self.size))
        let title = NSTextField(labelWithString: "Alerts")
        title.frame = NSRect(x: 24, y: 308, width: 120, height: 24)
        root.addSubview(title)
        alerts.sizeToFit()
        alerts.setFrameOrigin(NSPoint(x: 400, y: 310))
        alerts.setAccessibilityLabel("Alerts")
        alerts.target = self
        alerts.action = #selector(toggle)
        root.addSubview(alerts)

        level.frame = NSRect(x: 24, y: 256, width: 432, height: 36)
        level.setAccessibilityLabel("Volume")
        level.numberOfTickMarks = 11
        level.allowsTickMarkValuesOnly = true
        level.isContinuous = false
        level.target = self
        level.action = #selector(adjust)
        root.addSubview(level)

        let preview = PreviewTile()
        preview.route = route
        preview.play = { [weak self] in self?.play() }
        root.addSubview(preview)
        warning.isHidden = true
        for (field, identifier, y) in [
            (changes, "changes", 226), (result, "result", 128), (validation, "validation", 100),
            (warning, "warning", 72), (route, "route", 26),
        ] {
            field.frame = NSRect(x: 24, y: y, width: 432, height: 22)
            field.setAccessibilityIdentifier(identifier)
            root.addSubview(field)
        }

        digest.setAccessibilityIdentifier("digest")
        digest.sizeToFit()
        digest.setFrameOrigin(NSPoint(x: 24, y: 372))
        digest.target = self
        digest.action = #selector(changeDigest)
        root.addSubview(digest)

        native.digest = digest
        native.setAccessibilityIdentifier("digestNative")
        native.frame = NSRect(x: 136, y: 370, width: 132, height: 24)
        root.addSubview(native)
        saved.setAccessibilityIdentifier("digestSaved")
        saved.frame = NSRect(x: 274, y: 370, width: 184, height: 24)
        root.addSubview(saved)
        view = root
    }

    @objc private func toggle() {
        edits += 1
        if fault == .revertedSwitch { alerts.state = .off }
        let state = alerts.state == .on ? "on" : "off"
        changes.stringValue = "Alerts \(state), change \(edits)"
    }

    @objc private func adjust() {
        edits += 1
        if fault == .staleLevel && level.integerValue == 5 { return }
        changes.stringValue = "Level \(level.integerValue), change \(edits)"
    }

    @objc private func changeDigest() {
        native.actions += 1
        native.stringValue = digest.state == .on ? "On" : "Off"
        if native.actions == 2 {
            if fault == .staleDigestValue { digest.stale = true }
            if fault == .missingDigestWrite { return }
        }
        emailEnabled = digest.state == .on
        writes += 1
        saved.stringValue = "Saved \(emailEnabled ? "on":"off"), writes \(writes)"
    }

    private func play() {
        recordPreview()
        if fault == .duplicatePreview { recordPreview() }
        pending?.cancel()
        pending = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(80)) } catch { return }
            guard let self, !Task.isCancelled else { return }
            warning.isHidden = fault != .lateWarning
            validation.stringValue = "Checked"
        }
    }

    private func recordPreview() {
        previews += 1
        result.stringValue =
            alerts.state == .on ? "Played \(previews) at \(level.integerValue)" : "Muted \(previews)"
    }
}

// The short printed title and underlying cell state may disagree with
// the attributes reported by the control.
private final class DigestButton: NSButton {
    var stale = false
    override func accessibilityTitle() -> String? { "Daily email" }
    override func accessibilityValue() -> Any? { NSNumber(value: stale ? 1 : state.rawValue) }
}

// Read the native state directly, independently of the accessibility
// getter and of the recorded preference. Count every delivered action.
private final class DigestStatus: NSTextField {
    weak var digest: NSButton?
    var actions = 0
    override func accessibilityValue() -> String? {
        guard let digest else { return nil }
        let state = digest.state == .on ? "On" : "Off"
        return "\(state), \(actions) \(actions == 1 ? "action" : "actions")"
    }
}

private final class PreviewTile: NSView {
    weak var route: NSTextField?
    var play: (() -> Void)?
    private var presses = 0
    private var doubles = 0

    init() {
        super.init(frame: NSRect(x: 24, y: 164, width: 240, height: 46))
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel("Preview sound")
        setAccessibilityEnabled(true)
        let recognizer = NSClickGestureRecognizer(target: self, action: #selector(doubleClick))
        recognizer.numberOfClicksRequired = 2
        addGestureRecognizer(recognizer)
    }

    required init?(coder: NSCoder) { nil }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.controlBackgroundColor.setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 8, yRadius: 8).fill()
        let label = NSAttributedString(
            string: "Double-click to preview sound",
            attributes: [.font: NSFont.systemFont(ofSize: 14), .foregroundColor: NSColor.labelColor])
        label.draw(at: NSPoint(x: 14, y: 14))
    }

    override func accessibilityPerformPress() -> Bool {
        presses += 1
        activate()
        return true
    }

    @objc private func doubleClick() {
        doubles += 1
        activate()
    }

    private func activate() {
        route?.stringValue = "Press \(presses), double \(doubles)"
        play?()
    }
}
