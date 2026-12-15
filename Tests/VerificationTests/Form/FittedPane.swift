import AppKit

/// Each action sees the full selection. Reading it only after the click
/// returns would miss an incorrect selection inside the callback.
final class FittedPane: NSView {
    private(set) var controls = [NSControl]()
    private var actions = Array(repeating: 0, count: FittedGroup.titles.count)
    private var recipient = -1
    private var duringAction = [Int]()

    init(_ group: FittedGroup) {
        super.init(frame: NSRect(x: 0, y: 0, width: 480, height: 608))
        let size: NSControl.ControlSize =
            switch group.size {
            case .regular: .regular
            case .small: .small
            case .mini: .mini
            case .large: .large
            }
        for (row, title) in FittedGroup.titles.enumerated() {
            let control: NSControl
            switch group.kind {
            case .checkbox: control = NSButton(checkboxWithTitle: title, target: nil, action: nil)
            case .radio: control = NSButton(radioButtonWithTitle: title, target: nil, action: nil)
            case .push: control = NSButton(title: title, target: nil, action: nil)
            case .toggle:
                control = NSSwitch()
                control.setAccessibilityLabel(title)
            }
            control.controlSize = size
            if control is NSButton {
                control.font = .systemFont(ofSize: NSFont.systemFontSize(for: size))
            }
            control.setAccessibilityIdentifier(group.identifier(row))
            if group.rightToLeft { control.userInterfaceLayoutDirection = .rightToLeft }
            control.target = self
            control.action = #selector(commit)
            control.sizeToFit()
            control.setFrameOrigin(group.origin(row))
            controls.append(control)
            addSubview(control)
        }
    }

    required init?(coder: NSCoder) { nil }

    private var states: [Int] {
        controls.map { control in
            if let button = control as? NSButton { return button.state.rawValue }
            return (control as? NSSwitch)?.state.rawValue ?? -1
        }
    }

    @objc private func commit(_ sender: NSControl) {
        guard let row = controls.firstIndex(of: sender) else { return }
        recipient = row
        actions[row] += 1
        duringAction = states
    }

    var result: FittedResult {
        let reported = controls.map { control in
            window.map { convert($0.convertFromScreen(control.accessibilityFrame()), from: nil) } ?? .zero
        }
        return FittedResult(
            recipient: recipient, actions: actions, duringAction: duringAction, states: states,
            frames: controls.map(\.frame), accessibilityFrames: reported)
    }
}
