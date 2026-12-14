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
            }
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.titled, .closable], backing: .buffered, defer: false)
        self.window = window
        window.isReleasedWhenClosed = false
        window.title = "AppKit Reference"
        switch fault.workflow {
        case .form: window.contentViewController = TaskForm(fault: fault)
        case .picker: window.contentViewController = SpacePicker(fault: fault)
        case .settings: window.contentViewController = NotificationSettings(fault: fault)
        }
        window.setContentSize(size)
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}
