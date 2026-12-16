import AppKit
import AppKitTesting

struct Failure: Error, CustomStringConvertible {
    let description: String
    init(_ message: String) { description = message }
}

@MainActor
private final class Observer: NSObject {
    private var presented = false
    private weak var parent: NSWindow?
    private weak var borrowed: NSWindow?
    private weak var controller: NSWindowController?
    private weak var content: NSView?

    func track(parent: NSWindow, sheet: NSWindow) throws {
        guard let controller = sheet.windowController, let content = sheet.contentView else {
            throw Failure("Expected a sheet with a controller and content")
        }
        self.parent = parent
        borrowed = sheet
        self.controller = controller
        self.content = content
    }

    func checkSheet(_ sheet: NSWindow) throws {
        guard sheet === borrowed, let controller, controller.isWindowLoaded, controller.window === sheet,
            let content, sheet.contentView === content, content.window === sheet,
            sheet.windowNumber > 0
        else { throw Failure("Expected the original hidden sheet, controller, content and a window number") }
    }

    func checkRelease() throws {
        guard parent == nil, borrowed == nil, controller == nil, content == nil else {
            throw Failure("The study retained a window, sheet controller or content after the run")
        }
    }

    override init() {
        super.init()
        for event in [
            NSApplication.didBecomeActiveNotification, NSWindow.didBecomeKeyNotification,
            NSWindow.didBecomeMainNotification, NSWindow.didChangeOcclusionStateNotification,
        ] {
            NotificationCenter.default.addObserver(
                self, selector: #selector(observed), name: event, object: nil)
        }
    }

    @objc private func observed(_ notification: Notification) {
        if notification.name != NSWindow.didChangeOcclusionStateNotification
            || (notification.object as? NSWindow)?.isVisible == true
        {
            presented = true
        }
    }

    func check() throws {
        guard !presented, !NSApp.isActive, NSApp.keyWindow == nil, NSApp.mainWindow == nil,
            !NSApp.windows.contains(where: \.isVisible)
        else { throw Failure("Unexpected foreground activity") }
    }
}

@main
struct QuietDriver {
    @MainActor
    static func main() {
        do {
            try run()
        } catch {
            FileHandle.standardError.write(Data("Quiet test failed. \(error)\n".utf8))
            exit(1)
        }
    }

    @MainActor
    private static func run() throws {
        _ = NSApplication.shared
        let observer = Observer()
        try observer.check()
        var traces: [Trace] = []
        for scenario in ["url", "file", "torrent"] {
            for method in ["click", "return"] {
                let row = try autoreleasepool {
                    try exercise(scenario: scenario, method: method, observer: observer)
                }
                try observer.check()
                try observer.checkRelease()
                traces.append(row)
            }
        }
        try JSONEncoder().encode(traces).write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
    }

    @MainActor
    private static func exercise(scenario: String, method: String, observer: Observer) throws -> Trace {
        guard let study = Study(scenario: scenario) else {
            throw Failure("Could not create the study for \(scenario)")
        }
        let owner = Capture(
            contentRect: NSRect(x: 0, y: 0, width: 640, height: 380),
            styleMask: .titled, backing: .buffered, defer: false)
        owner.isReleasedWhenClosed = false
        study.start(in: owner)
        guard let sheet = owner.requestedSheet else { throw Failure("No sheet requested") }
        try observer.track(parent: owner, sheet: sheet)
        try observer.checkSheet(sheet)
        let host = try AppKitHost(window: sheet)
        defer {
            host.close()
            owner.retainedCompletion = nil
            owner.requestedSheet = nil
            owner.close()
        }
        var result = Trace(scenario: scenario, method: method)
        let field = host.byRole(.textField)
        let submit = host.byRole(.button, name: scenario == "url" ? "Open" : "Rename")
        let cancel = host.byRole(.button, name: "Cancel")

        func read(_ step: String) throws {
            try observer.checkSheet(sheet)
            let input = try field.exactlyOne()
            if step != "start", try !input.hasFocusNow() { throw Failure("Lost focus at \(step)") }
            guard let text = input.atLookup.value, input.atLookup.isEnabled,
                study.receipt == "None"
            else { throw Failure("Missing field or early submission at \(step)") }
            result.samples.append(try Sample(step, text, submit.read().isEnabled, cancel.read().isEnabled))
            try host.checkIsolation()
        }

        try read("start")
        try field.exactlyOne().focusForEditing(requiringCenterHit: true)
        if scenario == "url" {
            try host.typePrintableASCII("https")
            try read("scheme")
            try host.typePrintableASCII(":")
            try read("colon")
            try host.typePrintableASCII("/")
            try read("slash")
            try host.typePrintableASCII("/")
            try read("prefix")
            try host.typePrintableASCII("x")
            try read("suffix")
            try host.pressKey(.delete)
            try read("back")
            try host.typePrintableASCII("example.invalid")
            try read("complete")
            // Submitting the URL would ask the application to dismiss a sheet.
        } else {
            try host.pressKey(.rightArrow, modifiers: .command)
            try host.typePrintableASCII("x")
            try read("changed")
            try host.pressKey(.delete)
            try read("restored")
            try host.pressKey(.leftArrow, modifiers: [.shift, .command])
            try host.pressKey(.delete)
            try read("empty")
            try host.typePrintableASCII("report")
            try read("complete")
            if method == "click" {
                try submit.exactlyOne().press(requiringCenterHit: true)
            } else {
                guard try submit.exactlyOne().performKeyEquivalent(.return) else {
                    throw Failure("Declined Return")
                }
            }
        }
        guard let request = study.receipt else { throw Failure("No receipt") }
        result.request = request
        try observer.checkSheet(sheet)
        try host.checkIsolation()
        return result
    }
}
