import AppKit

/// Native grouping and cycling are left to AppKit. The receipt exposes the
/// chosen schedule separately from the intermediate control values.
@MainActor
final class SchedulePane: NSViewController {
    static let size = NSSize(width: 440, height: 366)

    private let fault: Fault
    private let daily = NSButton(radioButtonWithTitle: "Daily", target: nil, action: nil)
    private let weekly = NSButton(radioButtonWithTitle: "Weekly", target: nil, action: nil)
    private let notifications = NSButton(checkboxWithTitle: "Notifications", target: nil, action: nil)
    private let changes = NSTextField(labelWithString: "Unchanged")
    private let receipt = NSTextField(labelWithString: "Unsaved")
    private let pointer = NSTextField(labelWithString: "0")
    private let copies = CopiesStepper()
    private let audience = AudienceControl(
        labels: ["Mine", "Team"], trackingMode: .selectOne, target: nil, action: nil)
    private let effects = NSTextField(labelWithString: "Unchanged")
    private let mouse = NSTextField(labelWithString: "0 up, 0 down, 0 segment")
    private var edits = 0
    private var events = 0
    private var applications = 0

    init(fault: Fault) {
        self.fault = fault
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { nil }

    override func loadView() {
        let root = NSView(frame: NSRect(origin: .zero, size: Self.size))
        for (button, x) in [(daily, 24), (weekly, 150)] {
            button.target = self
            button.action = #selector(cadenceChanged)
            button.sizeToFit()
            button.setFrameOrigin(NSPoint(x: x, y: 316))
            root.addSubview(button)
        }
        daily.state = .on
        notifications.allowsMixedState = fault != .lostMixed
        notifications.state = fault == .lostMixed ? .off : .mixed
        notifications.target = self
        notifications.action = #selector(notificationChanged)
        notifications.sizeToFit()
        notifications.setFrameOrigin(NSPoint(x: 24, y: 276))
        root.addSubview(notifications)
        let apply = ApplyButton(title: "Apply", target: self, action: #selector(applySchedule))
        apply.frame = NSRect(x: 24, y: 186, width: 130, height: 36)
        apply.setAccessibilityLabel("Apply")
        apply.counter = pointer
        root.addSubview(apply)

        let title = NSTextField(labelWithString: "Copies")
        title.frame = NSRect(x: 24, y: 82, width: 80, height: 22)
        root.addSubview(title)
        copies.minValue = 1
        copies.maxValue = 10
        copies.increment = 1
        copies.integerValue = 5
        copies.setAccessibilityLabel("Copies")
        copies.target = self
        copies.action = #selector(copiesChanged)
        copies.pressed = { [weak self] in self?.showMouseDowns() }
        copies.sizeToFit()
        copies.setFrameOrigin(NSPoint(x: 100, y: 80))
        root.addSubview(copies)
        audience.setAccessibilityLabel("Audience")
        audience.selectedSegment = 0
        audience.target = self
        audience.action = #selector(audienceChanged)
        audience.pressed = { [weak self] in self?.showMouseDowns() }
        audience.sizeToFit()
        audience.setFrameOrigin(NSPoint(x: 160, y: 80))
        root.addSubview(audience)
        for (label, id, y) in [
            (changes, "changes", 238), (receipt, "receipt", 152), (pointer, "pointer", 124),
            (effects, "effects", 32), (mouse, "nativeMouse", 6),
        ] {
            label.setAccessibilityIdentifier(id)
            label.frame = NSRect(x: 24, y: y, width: 392, height: 22)
            root.addSubview(label)
        }
        view = root
    }

    private var cadence: String { weekly.state == .on ? weekly.title : daily.title }

    private func showMouseDowns() {
        mouse.stringValue = "\(copies.up) up, \(copies.down) down, \(audience.downs) segment"
    }

    private var notificationState: String {
        switch notifications.state {
        case .on: "On"
        case .off: "Off"
        default: "Mixed"
        }
    }

    @objc private func cadenceChanged() {
        edits += 1
        if fault == .weeklyReverted {
            weekly.state = .off
            daily.state = .on
        }
        if fault != .staleCadence { changes.stringValue = "\(cadence), change \(edits)" }
    }

    @objc private func notificationChanged() {
        edits += 1
        changes.stringValue = "\(notificationState), change \(edits)"
    }

    @objc private func applySchedule() {
        save()
        if fault == .doubleApply { save() }
    }

    private func save() {
        applications += 1
        let saved = fault == .wrongCadence ? daily.title : cadence
        receipt.stringValue = "Applied \(applications) \(saved) \(notificationState)"
    }

    @objc private func copiesChanged() {
        events += 1
        effects.stringValue = "Copies \(copies.integerValue), event \(events)"
    }

    @objc private func audienceChanged() {
        events += 1
        let title = audience.label(forSegment: audience.selectedSegment) ?? "Unknown"
        effects.stringValue = "\(title), event \(events)"
    }
}

/// Only visible pointer input enters these overrides. AppKit handles the
/// tracking, hit region, value changes and target dispatch.
private final class CopiesStepper: NSStepper {
    private(set) var up = 0
    private(set) var down = 0
    var pressed: (() -> Void)?

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        let upper = isFlipped ? point.y < bounds.midY : point.y >= bounds.midY
        if upper { up += 1 } else { down += 1 }
        pressed?()
        super.mouseDown(with: event)
    }
}

private final class AudienceControl: NSSegmentedControl {
    private(set) var downs = 0
    var pressed: (() -> Void)?

    override func mouseDown(with event: NSEvent) {
        downs += 1
        pressed?()
        super.mouseDown(with: event)
    }
}

private final class ApplyButton: NSButton {
    weak var counter: NSTextField?

    override func mouseDown(with event: NSEvent) {
        counter?.integerValue += 1
        super.mouseDown(with: event)
    }
}
