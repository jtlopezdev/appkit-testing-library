import AppKit

/// Repeated titles require row identity. No control overrides mouse tracking
/// or supplies a custom accessibility value.
@MainActor
final class CheckboxPane: NSView {
    private(set) var buttons = [NSButton]()
    private var actions = [Int]()
    private var overlays = [CheckboxOverlay?]()

    init(_ group: CheckboxGroup) {
        super.init(frame: NSRect(x: 0, y: 0, width: 410, height: 524))
        for row in group.widths.indices {
            let box = NSButton(checkboxWithTitle: group.title, target: self, action: #selector(toggle))
            box.setAccessibilityIdentifier(group.identifier(row))
            if group.small {
                box.controlSize = .small
                box.font = .systemFont(ofSize: NSFont.systemFontSize(for: .small))
            }
            if group.rightToLeft { box.userInterfaceLayoutDirection = .rightToLeft }
            box.frame = group.frame(row)
            buttons.append(box)
            actions.append(0)
            addSubview(box)
            let overlay = group.overlay(row).map(CheckboxOverlay.init(frame:))
            overlays.append(overlay)
            if let overlay { addSubview(overlay) }
        }
    }

    required init?(coder: NSCoder) { nil }

    @objc private func toggle(_ sender: NSButton) {
        if let row = buttons.firstIndex(of: sender) { actions[row] += 1 }
    }

    func reading(_ row: Int) -> CheckboxReading {
        let box = buttons[row]
        let overlay = overlays[row]
        let accessible = window.map { convert($0.convertFromScreen(box.accessibilityFrame()), from: nil) }
        return CheckboxReading(
            id: box.accessibilityIdentifier(), frame: box.frame,
            accessibilityFrame: accessible ?? .zero, state: box.state.rawValue,
            actions: actions[row], overlay: overlay?.frame, overlayDowns: overlay?.downs ?? 0,
            overlayUps: overlay?.ups ?? 0)
    }
}

private final class CheckboxOverlay: NSView {
    private(set) var downs = 0
    private(set) var ups = 0

    override func isAccessibilityElement() -> Bool { false }
    override func mouseDown(with event: NSEvent) { downs += 1 }
    override func mouseUp(with event: NSEvent) { ups += 1 }
}
