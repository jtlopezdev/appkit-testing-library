import AppKit

/// Drag staff from a fixed list onto shifts. Option adds a person without
/// replacing the current assignment. Thursday is locked.
@MainActor
final class RosterPane: NSViewController {
    static let size = NSSize(width: 664, height: 470)
    private let fault: Fault
    private let days = ["Tue", "Wed", "Thu"]
    private var members = ["Jo", "Kim", "Lee"]
    private var shifts: [NSButton] = []
    private var previous = ""
    private var publishes = 0

    private let roster = NSTextField(labelWithString: "")
    private let status = NSTextField(labelWithString: "Choose a shift")
    private let visits = NSTextField(labelWithString: "None")
    private let input = NSTextField(labelWithString: "Idle")
    private let counts = NSTextField(labelWithString: "")
    private let receipt = NSTextField(labelWithString: "No roster")
    private let pointer = NSTextField(labelWithString: "0")
    private let windowDowns = NSTextField(labelWithString: "0")
    private var downs = 0
    private var ups = 0
    private var presses = 0
    private var slotActions = 0
    private var visited: [String] = []
    private var trace: [(metadata: String, point: NSPoint)] = []

    init(fault: Fault) {
        self.fault = fault
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { nil }

    override func loadView() {
        let root = RosterBoard(frame: NSRect(origin: .zero, size: Self.size))
        for (name, y) in [("Ari", 40), ("Bo", 168)] {
            let person = RosterCard(frame: NSRect(x: 32, y: y, width: 128, height: 64))
            person.setAccessibilityElement(true)
            person.setAccessibilityRole(.button)
            person.setAccessibilityLabel(name)
            person.setAccessibilityEnabled(true)
            person.input = { [weak self, weak person] event in
                if let person { self?.receive(event, from: person, name: name) }
            }
            person.press = { [weak self] in
                self?.presses += 1
                self?.status.stringValue = "Selected " + name
                self?.showCounts()
            }
            root.addSubview(person)
        }
        for (i, name) in days.enumerated() {
            let shift = NSButton(title: name, target: self, action: #selector(openShift))
            shift.setAccessibilityLabel(name)
            shift.bezelStyle = .regularSquare
            shift.frame = NSRect(x: i == 1 ? 472 : 248, y: i == 2 ? 168 : 40, width: 144, height: 64)
            root.addSubview(shift)
            shifts.append(shift)
        }
        let publish = CountedButton(title: "Publish roster", target: self, action: #selector(save))
        publish.setAccessibilityLabel("Publish roster")
        publish.counter = pointer
        publish.frame = NSRect(x: 464, y: 184, width: 160, height: 36)
        root.addSubview(publish)
        input.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
        for (i, pair) in [
            (roster, "members"), (status, "status"), (visits, "visits"), (input, "input"),
            (counts, "counts"), (receipt, "receipt"), (pointer, "pointer"), (windowDowns, "downs"),
        ].enumerated() {
            let (label, identifier) = pair
            label.setAccessibilityIdentifier(identifier)
            label.frame = NSRect(x: 32, y: 248 + 26 * i, width: 600, height: 22)
            root.addSubview(label)
        }
        view = root
        refresh()
        showCounts()
    }

    func recordWindowDown() { windowDowns.integerValue += 1 }

    private var summary: String {
        zip(days, members).map { $0 + " " + $1 }.joined(separator: " | ")
    }

    private func refresh() {
        roster.stringValue = summary
        for i in days.indices {
            shifts[i].title = days[i] + " " + members[i] + (i == 2 ? " (locked)" : "")
        }
    }

    private func showCounts() {
        counts.stringValue = "\(downs) down, \(ups) up, \(presses) AX, \(slotActions) slots"
    }

    @objc private func openShift() {
        slotActions += 1
        showCounts()
    }

    private func receive(_ event: NSEvent, from card: RosterCard, name: String) {
        let point = view.convert(event.locationInWindow, from: nil)
        let day = shifts.firstIndex { $0.frame.contains(point) }
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let phase: String
        switch event.type {
        case .leftMouseDown:
            phase = "D"
            downs += 1
            trace.removeAll()
            visited.removeAll()
        case .leftMouseDragged:
            phase = "M"
            if let day, visited.last != days[day],
                !(fault == .missedShiftPreview && day == 0 && name == "Ari")
            {
                visited.append(days[day])
            }
        case .leftMouseUp:
            phase = "U"
            ups += 1
            drop(name, on: day, adding: flags.contains(.option))
        default: return
        }
        let metadata =
            "\(phase)\(event.clickCount)/\(event.buttonNumber)/\(flags.rawValue >> 16)/\(event.pressure)"
        // Keep every change in metadata and the last location before release.
        // Motion can be coalesced differently on successive drags.
        if phase == "M" && trace.last?.metadata == metadata { trace.removeLast() }
        trace.append((metadata, card.convert(event.locationInWindow, from: nil)))
        input.stringValue = name + trace.map { " \($0.metadata)@\($0.point.x),\($0.point.y)" }.joined()
        visits.stringValue = visited.isEmpty ? "None" : visited.joined(separator: " ")
        showCounts()
    }

    private func drop(_ name: String, on day: Int?, adding: Bool) {
        guard let day else {
            status.stringValue = "Cancelled"
            return
        }
        if day == 2 && fault != .acceptedLockedShift {
            status.stringValue = "Thu locked"
            return
        }
        previous = summary
        let person = fault == .wrongShiftMember && day == 0 ? "Ari" : name
        if adding && fault != .replacedShift {
            members[day] += " " + person
            status.stringValue = "Added \(person) to \(days[day])"
        } else {
            members[day] = person
            status.stringValue = "Set \(days[day]) to \(person)"
        }
        if fault != .staleShiftDisplay || day != 0 { refresh() }
    }

    @objc private func save() {
        publish()
        if fault == .duplicateRoster { publish() }
    }

    private func publish() {
        publishes += 1
        let saved = fault == .savedOldRoster ? previous : summary
        receipt.stringValue = "Published \(publishes) \(saved)"
    }
}

private final class RosterBoard: NSView {
    override var isFlipped: Bool { true }
}

final class RosterCard: NSView {
    var input: ((NSEvent) -> Void)?
    var press: (() -> Void)?
    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.controlColor.setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 8, yRadius: 8).fill()
        let name = NSAttributedString(
            string: accessibilityLabel() ?? "",
            attributes: [.font: NSFont.systemFont(ofSize: 16), .foregroundColor: NSColor.labelColor])
        name.draw(
            at: NSPoint(x: bounds.midX - name.size().width / 2, y: bounds.midY - name.size().height / 2))
    }

    override func mouseDown(with event: NSEvent) { input?(event) }
    override func mouseDragged(with event: NSEvent) { input?(event) }
    override func mouseUp(with event: NSEvent) { input?(event) }
    override func accessibilityPerformPress() -> Bool {
        press?()
        return true
    }
}
