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
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: TaskForm.size),
                              styleMask: [.titled, .closable], backing: .buffered, defer: false)
        self.window = window
        window.isReleasedWhenClosed = false
        window.title = "AppKit Reference"
        window.contentViewController = TaskForm(fault: fault)
        window.setContentSize(TaskForm.size)
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}
