import AppKit

/// The same window is borrowed while hidden and presented by the reference
/// app. The normal window route deliberately swallows clicks on Undo.
@MainActor
final class ArchiveWindow: NSWindow {
    private var intercepting = false

    override func sendEvent(_ event: NSEvent) {
        if let pane = contentViewController as? ArchivePane {
            if event.type == .leftMouseDown { intercepting = pane.intercept(event) }
            if intercepting && [.leftMouseDown, .leftMouseDragged, .leftMouseUp].contains(event.type) {
                if event.type == .leftMouseUp { intercepting = false }
                return
            }
        }
        super.sendEvent(event)
    }
}

/// A release-driven button beside a second button. A drag over the second
/// button must cancel the first action without invoking the other button.
@MainActor
final class ArchivePane: NSViewController {
    static let size = NSSize(width: 480, height: 340)

    private let fault: Fault
    private let archive = ArchiveButton(title: "Archive invoice", x: 24)
    private let undo = ArchiveButton(title: "Undo archive", x: 252)
    private let status = NSTextField(labelWithString: "Inbox")
    private let phase = NSTextField(labelWithString: "No action")
    private let state = NSTextField(labelWithString: "Idle")
    private let route = NSTextField(labelWithString: "")
    private let undoRoute = NSTextField(labelWithString: "")
    private let routed = NSTextField(labelWithString: "0")
    private var count = 0
    private var undos = 0
    private var interceptions = 0

    init(fault: Fault) {
        self.fault = fault
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { nil }

    override func loadView() {
        let root = NSView(frame: NSRect(origin: .zero, size: Self.size))
        let title = NSTextField(labelWithString: "Invoice")
        title.font = .boldSystemFont(ofSize: 18)
        let labels = [
            (title, "record", 292), (status, "status", 186), (phase, "phase", 156),
            (state, "highlight", 126), (route, "delivery", 96), (undoRoute, "undoRoute", 66),
            (routed, "windowDowns", 36),
        ]
        for (field, identifier, y) in labels {
            field.setAccessibilityIdentifier(identifier)
            field.frame = NSRect(x: 24, y: y, width: 432, height: 26)
            root.addSubview(field)
        }
        archive.fault = fault
        archive.setAccessibilityIdentifier("archiveAction")
        archive.invoke = { [weak self] phase in
            guard let self else { return }
            self.phase.stringValue = phase
            count += 1
            let record = fault == .wrongArchive ? "Receipt" : "Invoice"
            status.stringValue = "Archived \(count) \(record)"
        }
        archive.changed = { [weak self] in self?.refresh() }
        undo.invoke = { [weak self] _ in
            guard let self else { return }
            undos += 1
            status.stringValue = "Restored Invoice"
            refresh()
        }
        root.addSubview(archive)
        root.addSubview(undo)
        view = root
        refresh()
    }

    func intercept(_ event: NSEvent) -> Bool {
        routed.integerValue += 1
        guard undo.bounds.contains(undo.convert(event.locationInWindow, from: nil)) else { return false }
        interceptions += 1
        refresh()
        return true
    }

    private func refresh() {
        state.stringValue = archive.armed ? "Armed" : "Idle"
        route.stringValue = archive.delivery
        undoRoute.stringValue = "\(undos) undo, \(interceptions) intercepted"
    }
}

final class ArchiveButton: NSView {
    var fault: Fault?
    var invoke: ((String) -> Void)?
    var changed: (() -> Void)?
    private(set) var armed = false
    private let title: String
    private var downs = 0
    private var ups = 0
    private var drags = 0
    private var presses = 0
    private var dragged = false

    var delivery: String {
        let noun = drags == 1 ? "drag" : "drags"
        return "\(downs) down, \(ups) up, \(drags) \(noun), \(presses) AX"
    }

    init(title: String, x: CGFloat) {
        self.title = title
        super.init(frame: NSRect(x: x, y: 222, width: 204, height: 52))
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel(title)
        setAccessibilityEnabled(true)
    }

    required init?(coder: NSCoder) { nil }

    override func draw(_ dirtyRect: NSRect) {
        // Fixed high-contrast colors make a stuck highlight distinguishable in
        // either appearance. The external test samples away from the caption.
        let blue = NSColor(srgbRed: 0.08, green: 0.27, blue: 0.72, alpha: 1)
        (armed ? blue : NSColor(white: 0.90, alpha: 1)).setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 8, yRadius: 8).fill()
        let label = NSAttributedString(
            string: title,
            attributes: [
                .font: NSFont.systemFont(ofSize: 15), .foregroundColor: armed ? NSColor.white : NSColor.black,
            ])
        let size = label.size()
        label.draw(at: NSPoint(x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2))
    }

    override func accessibilityPerformPress() -> Bool {
        presses += 1
        invoke?("On AX press")
        changed?()
        return true
    }

    override func mouseDown(with event: NSEvent) {
        downs += 1
        dragged = false
        armed = bounds.contains(convert(event.locationInWindow, from: nil))
        if armed && fault == .archivedOnDown { invoke?("On down") }
        needsDisplay = true
        changed?()
    }

    override func mouseDragged(with event: NSEvent) {
        // Count sequences with a drag. The window server can coalesce motion.
        if !dragged { drags += 1 }
        dragged = true
        armed = bounds.contains(convert(event.locationInWindow, from: nil))
        needsDisplay = true
        changed?()
    }

    override func mouseUp(with event: NSEvent) {
        ups += 1
        let inside = bounds.contains(convert(event.locationInWindow, from: nil))
        if fault == .archivedOutside
            || (armed && inside && fault != .archivedOnDown && fault != .ignoredRelease)
        {
            invoke?("On up")
            if fault == .duplicateArchive { invoke?("On up") }
        }
        armed = fault == .stuckHighlight
        // A redraw after an accepted drag can leave the caption intact but
        // lose the label exposed to accessibility clients.
        if fault == .lostArchiveLabel && inside && dragged { setAccessibilityLabel(nil) }
        needsDisplay = true
        changed?()
    }
}
