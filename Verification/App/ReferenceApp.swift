import AppKit

@main
@MainActor
final class ReferenceApp: NSObject, NSApplicationDelegate {
    private var window: NSWindow?

    static func main() {
        let app = NSApplication.shared
        let delegate = ReferenceApp()
        app.delegate = delegate
        app.setActivationPolicy(.regular)
        withExtendedLifetime(delegate) { app.run() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        if let sample = ProcessInfo.processInfo.environment["PLAIN_WINDOW"] {
            let plain = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 400, height: 300), styleMask: [.titled, .closable],
                backing: .buffered, defer: false)
            window = plain
            plain.title = "AppKit Reference"
            if sample == "anonymous" {
                let button = NSButton(title: "", target: nil, action: nil)
                button.frame = NSRect(x: 40, y: 50, width: 160, height: 30)
                button.setAccessibilityLabel("")
                plain.contentView?.addSubview(button)
            }
            plain.center()
            plain.makeKeyAndOrderFront(nil)
            NSApp.activate()
            return
        }
        if let id = ProcessInfo.processInfo.environment["REFERENCE_FITTED"] {
            guard let group = FittedGroup.all.first(where: { $0.id == id }) else {
                NSApp.terminate(nil)
                return
            }
            let trial = ButtonWindow(group)
            window = trial
            trial.center()
            trial.makeKeyAndOrderFront(nil)
            NSApp.activate()
            return
        }
        if let id = ProcessInfo.processInfo.environment["REFERENCE_CHECKBOXES"] {
            guard let group = CheckboxGroup.all.first(where: { $0.id == id }) else {
                NSApp.terminate(nil)
                return
            }
            let trial = ButtonWindow(group)
            window = trial
            trial.center()
            trial.makeKeyAndOrderFront(nil)
            NSApp.activate()
            return
        }
        if let id = ProcessInfo.processInfo.environment["REFERENCE_CARET"] {
            guard let layout = CaretLayout.all.first(where: { $0.id == id }) else {
                NSApp.terminate(nil)
                return
            }
            let trial = CaretWindow(layout)
            window = trial
            trial.center()
            trial.makeKeyAndOrderFront(nil)
            guard trial.firstResponder === trial.pane.start else {
                NSApp.terminate(nil)
                return
            }
            NSApp.activate()
            return
        }
        let argument = ProcessInfo.processInfo.environment["REFERENCE_FAULT"] ?? "healthy"
        guard let fault = Fault(rawValue: argument) else {
            NSApp.terminate(nil)
            return
        }
        let size =
            switch fault.workflow {
            case .form: TaskForm.size
            case .picker: SpacePicker.size
            case .settings: NotificationSettings.size
            case .archive: ArchivePane.size
            case .draft: DraftPane.size
            case .transfer: TransferPane.size
            case .schedule: SchedulePane.size
            case .order: OrderPane.size
            case .shortcuts: ShortcutPane.size
            case .directory: DirectoryPane.size
            case .gallery: GalleryPane.size
            case .revision: RevisionPane.size
            case .label: LabelPane.size
            case .estimate: EstimatePane.size
            case .inventory: InventoryPane.size
            case .history: HistoryPane.size
            case .roster: RosterPane.size
            }
        let frame = NSRect(origin: .zero, size: size)
        let style: NSWindow.StyleMask = [.titled, .closable]
        let window =
            [.archive, .gallery, .label, .history, .roster].contains(fault.workflow)
            ? PointerWindow(contentRect: frame, styleMask: style, backing: .buffered, defer: false)
            : NSWindow(contentRect: frame, styleMask: style, backing: .buffered, defer: false)
        self.window = window
        window.isReleasedWhenClosed = false
        window.title = "AppKit Reference"
        switch fault.workflow {
        case .form: window.contentViewController = TaskForm(fault: fault)
        case .picker: window.contentViewController = SpacePicker(fault: fault)
        case .settings: window.contentViewController = NotificationSettings(fault: fault)
        case .archive: window.contentViewController = ArchivePane(fault: fault)
        case .draft:
            let draft = DraftPane(fault: fault)
            window.contentViewController = draft
            installMenu(for: draft)
        case .transfer: window.contentViewController = TransferPane(fault: fault)
        case .schedule: window.contentViewController = SchedulePane(fault: fault)
        case .order: window.contentViewController = OrderPane(fault: fault)
        case .shortcuts: window.contentViewController = ShortcutPane(fault: fault)
        case .directory: window.contentViewController = DirectoryPane(fault: fault)
        case .gallery: window.contentViewController = GalleryPane(fault: fault)
        case .revision: window.contentViewController = RevisionPane(fault: fault)
        case .label:
            window.contentViewController = LabelPane(fault: fault)
            installEditMenu()
        case .history:
            guard let raw = ProcessInfo.processInfo.environment["REFERENCE_HISTORY"],
                let mode = HistoryMode(rawValue: raw)
            else {
                NSApp.terminate(nil)
                return
            }
            let history = HistoryPane(fault: fault, mode: mode)
            window.contentViewController = history
            installEditMenu()
            if let menu = NSApp.mainMenu?.items.last?.submenu {
                let undo = menu.addItem(
                    withTitle: "Undo correction", action: #selector(HistoryPane.undoCorrection),
                    keyEquivalent: "z")
                let redo = menu.addItem(
                    withTitle: "Redo correction", action: #selector(HistoryPane.redoCorrection),
                    keyEquivalent: "Z")
                undo.target = history
                redo.target = history
            }
        case .inventory: window.contentViewController = InventoryPane(fault: fault)
        case .roster: window.contentViewController = RosterPane(fault: fault)
        case .estimate:
            window.contentViewController = EstimatePane(fault: fault)
            installEditMenu()
        }
        window.setContentSize(size)
        var start: LaunchFocus?
        if [.form, .revision, .label, .shortcuts].contains(fault.workflow) {
            // Do not open a field editor or its suggestions before the first click.
            let target = LaunchFocus()
            target.setAccessibilityElement(false)
            window.contentView?.addSubview(target)
            window.recalculateKeyViewLoop()
            window.initialFirstResponder = target
            window.makeFirstResponder(target)
            start = target
        }
        window.center()
        window.makeKeyAndOrderFront(nil)
        if let start, window.firstResponder !== start {
            NSApp.terminate(nil)
            return
        }
        NSApp.activate()
    }

    private func installEditMenu() {
        let main = NSMenu()
        let application = NSMenuItem()
        main.addItem(application)
        application.submenu = NSMenu(title: "Reference")
        let item = NSMenuItem()
        main.addItem(item)
        let edit = NSMenu(title: "Edit")
        item.submenu = edit
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        NSApp.mainMenu = main
    }

    private func installMenu(for draft: DraftPane) {
        let main = NSMenu()
        let application = NSMenuItem()
        main.addItem(application)
        application.submenu = NSMenu(title: "Reference")
        let item = NSMenuItem()
        main.addItem(item)
        let menu = NSMenu(title: "Draft")
        item.submenu = menu
        let review = menu.addItem(
            withTitle: "Review again", action: #selector(DraftPane.menuReview), keyEquivalent: "\r")
        review.keyEquivalentModifierMask = [.command, .shift]
        review.target = draft
        NSApp.mainMenu = main
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

// A passive launch destination. It must never enter the Tab loop.
private final class LaunchFocus: NSView {
    override var acceptsFirstResponder: Bool { true }
    override var canBecomeKeyView: Bool { false }
}
