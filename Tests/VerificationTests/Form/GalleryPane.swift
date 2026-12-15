import AppKit

/// Selection happens on release. A second release opens the chosen frame,
/// or compares a preview with the selection when holding Option and Shift.
@MainActor
final class GalleryPane: NSViewController {
    static let size = NSSize(width: 648, height: 298)
    private let fault: Fault
    private let ids = ["A", "B", "C", "D"]
    private let selection = NSTextField(labelWithString: "None")
    private let preview = NSTextField(labelWithString: "No preview")
    private let opened = NSTextField(labelWithString: "Closed")
    private let comparison = NSTextField(labelWithString: "No comparison")
    private let trace = NSTextField(labelWithString: "Idle")
    private let counts = NSTextField(labelWithString: "0 down, 0 up, 0 AX")
    private let windowDowns = NSTextField(labelWithString: "0")
    private var inputWindows: InputWindows?
    private var selected = IndexSet()
    private var anchor = 0
    private var downs = 0
    private var ups = 0
    private var presses = 0
    private var opens = 0

    init(fault: Fault) {
        self.fault = fault
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { nil }

    override func loadView() {
        let root = NSView(frame: NSRect(origin: .zero, size: Self.size))
        inputWindows = InputWindows(in: root, y: 2)
        for (index, id) in ids.enumerated() {
            let item = FrameButton(frame: NSRect(x: 24 + 160 * index, y: 216, width: 120, height: 56))
            item.setAccessibilityElement(true)
            item.setAccessibilityRole(.button)
            item.setAccessibilityLabel("Frame " + id)
            item.setAccessibilityEnabled(true)
            item.input = { [weak self, weak item] event in
                if let item { self?.record(event, in: item, at: index) }
            }
            item.released = { [weak self] event in self?.release(event, at: index) }
            item.press = { [weak self] in
                self?.presses += 1
                self?.showCounts()
                self?.select(index)
            }
            root.addSubview(item)
        }
        trace.font = .monospacedSystemFont(ofSize: 10, weight: .regular)
        for (label, identifier, x, y, width) in [
            (selection, "selection", 24, 164, 270), (preview, "preview", 344, 164, 270),
            (opened, "open", 24, 122, 270), (comparison, "comparison", 344, 122, 270),
            (trace, "events", 24, 76, 600), (counts, "counts", 24, 28, 320),
            (windowDowns, "windowDowns", 344, 28, 200),
        ] {
            label.frame = NSRect(x: x, y: y, width: width, height: 24)
            label.setAccessibilityIdentifier(identifier)
            root.addSubview(label)
        }
        view = root
    }

    func recordWindowDown() { windowDowns.integerValue += 1 }

    private func record(_ event: NSEvent, in item: NSView, at index: Int) {
        inputWindows?.record(event, at: item)
        let down = event.type == .leftMouseDown
        if down {
            downs += 1
            if event.clickCount == 1 { trace.stringValue = ids[index] }
        } else {
            ups += 1
        }
        let point = item.convert(event.locationInWindow, from: nil)
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask).rawValue >> 16
        let phase = down ? "D" : "U"
        trace.stringValue +=
            " \(phase)\(event.clickCount)/\(event.buttonNumber)/\(flags)/\(event.pressure)/\(point.x)/\(point.y)"
        showCounts()
    }

    private func showCounts() {
        counts.stringValue = "\(downs) down, \(ups) up, \(presses) AX"
    }

    private func select(_ index: Int) {
        anchor = index
        selected = IndexSet(integer: index)
        showSelection()
    }

    private func showSelection() {
        selection.stringValue = selected.map { ids[$0] }.joined(separator: " ")
    }

    private func release(_ event: NSEvent, at index: Int) {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if event.clickCount == 2 {
            if flags == [.option, .shift] {
                if fault != .ignoredAlternateOpen {
                    comparison.stringValue = "Compare \(ids[index]) with \(ids[anchor])"
                }
            } else if flags.isEmpty, fault != .ignoredFrameOpen {
                open(index)
                if fault == .duplicateFrameOpen { open(index) }
            }
        } else if flags.contains(.option) {
            preview.stringValue = "Preview " + ids[index]
            if flags == .option, fault == .optionChangesSelection { select(index) }
        } else if flags == .command {
            if fault == .ignoredCommandToggle { return }
            if selected.contains(index) { selected.remove(index) } else { selected.insert(index) }
            showSelection()
        } else if flags == .shift, fault != .missingRange {
            selected = IndexSet(integersIn: min(anchor, index)...max(anchor, index))
            showSelection()
        } else {
            select(index)
        }
    }

    private func open(_ index: Int) {
        opens += 1
        opened.stringValue = "Opened \(opens) " + ids[fault == .wrongFrame ? 0 : index]
    }
}

final class FrameButton: NSView {
    var input: ((NSEvent) -> Void)?
    var released: ((NSEvent) -> Void)?
    var press: (() -> Void)?
    private var armed = false

    override func draw(_ dirtyRect: NSRect) {
        NSColor.controlColor.setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 8, yRadius: 8).fill()
        let title = NSAttributedString(
            string: accessibilityLabel() ?? "",
            attributes: [.font: NSFont.systemFont(ofSize: 16), .foregroundColor: NSColor.labelColor])
        title.draw(
            at: NSPoint(x: bounds.midX - title.size().width / 2, y: bounds.midY - title.size().height / 2))
    }

    override func mouseDown(with event: NSEvent) {
        input?(event)
        armed = bounds.contains(convert(event.locationInWindow, from: nil))
    }

    override func mouseUp(with event: NSEvent) {
        input?(event)
        defer { armed = false }
        if armed && bounds.contains(convert(event.locationInWindow, from: nil)) { released?(event) }
    }

    override func accessibilityPerformPress() -> Bool {
        press?()
        return true
    }
}
