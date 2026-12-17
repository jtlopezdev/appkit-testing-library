// SPDX-FileCopyrightText: 2026 AppKitTesting contributors
// SPDX-License-Identifier: MPL-2.0

import AppKit

// The companion XCUITest app compiles these identical controls without
// linking AppKitTesting, Swift Testing or the hidden driver's assertions.
final class SearchPanel: NSView {
    private(set) var field = NSSearchField()
    var collapseOnResize = false

    init() {
        super.init(frame: .zero)
        field.frame = NSRect(x: 12, y: 12, width: 200, height: 28)
        field.setAccessibilityLabel("Filter")
        addSubview(field)
    }

    required init?(coder: NSCoder) { nil }

    func complete(replace: Bool) {
        if replace {
            let next = NSSearchField(frame: field.frame)
            next.setAccessibilityLabel("Filter")
            next.stringValue = field.stringValue
            replaceSubview(field, with: next)
            field = next
        }
        addSubview(NSTextField(labelWithString: "Ready"))
    }

    override func resizeSubviews(withOldSize oldSize: NSSize) {
        super.resizeSubviews(withOldSize: oldSize)
        if collapseOnResize, let editor = field.currentEditor() {
            editor.selectedRange = NSRange(location: NSMaxRange(editor.selectedRange), length: 0)
        }
    }
}

enum SaveFault: String, CaseIterable {
    case healthy, otherRow, otherWindow, extraDestination, wrongPriority
}

final class Records: NSStackView {
    func connect(
        to neighbor: Records, fault: SaveFault,
        announce: @escaping @MainActor (NSWindow, String, NSAccessibilityPriorityLevel) -> Void
    ) {
        onSave = { [weak self, weak neighbor] window, row in
            guard let self, let neighbor, let otherWindow = neighbor.window else { return }
            let model = fault == .otherWindow ? neighbor : self
            model.saved.append(fault == .otherRow ? "Grace" : row)
            announce(window, "Saved", fault == .wrongPriority ? .low : .high)
            if fault == .extraDestination { announce(otherWindow, "Saved", .high) }
        }
    }

    var saved: [String] = []
    var onSave: ((NSWindow, String) -> Void)?

    init() {
        super.init(frame: .zero)
        orientation = .vertical
        for name in ["Grace", "Ada"] {
            let row = SaveRow(name: name)
            row.onSave = { [weak self] window in self?.onSave?(window, name) }
            addArrangedSubview(row)
        }
    }

    required init?(coder: NSCoder) { nil }
}

private final class SaveRow: NSStackView {
    private let status = NSTextField(labelWithString: "Ready")
    var onSave: ((NSWindow) -> Void)?

    init(name: String) {
        super.init(frame: .zero)
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel(name)
        addArrangedSubview(NSButton(title: "Save", target: self, action: #selector(save)))
        addArrangedSubview(status)
    }

    required init?(coder: NSCoder) { nil }

    @objc private func save() {
        guard let window else { return }
        status.stringValue = "Saved"
        onSave?(window)
    }
}

final class LabelPair: NSView {
    let first = NSTextField(labelWithString: "Ready")
    let second = NSTextField(labelWithString: "Today")

    init(overlap: Bool) {
        super.init(frame: .zero)
        first.frame = NSRect(x: 0, y: 0, width: 100, height: 30)
        second.frame = NSRect(x: overlap ? 99 : 100, y: 0, width: 100, height: 30)
        addSubview(first)
        addSubview(second)
    }

    required init?(coder: NSCoder) { nil }
}

@MainActor
func minimumPanel(tooSmall: Bool) -> NSView {
    let root = NSView()
    let minimum = root.widthAnchor.constraint(greaterThanOrEqualToConstant: tooSmall ? 123 : 124)
    minimum.priority = .defaultHigh
    minimum.isActive = true
    return root
}
