import AppKit
import AppKitTesting

/// The opt-in replay uses one appearance per process. Check each actual
/// fixture, including borrowed windows and the independent route probes.
@MainActor
final class AppearanceAudit {
    private struct Fixture {
        weak var window: NSWindow?
        weak var content: NSView?
        weak var controller: NSViewController?

        var retained: Bool { window != nil || content != nil || controller != nil }
    }

    let name: String
    let appearance: NSAppearance
    private var fixtures: [Fixture] = []
    var count: Int { fixtures.count }

    init(_ name: String) throws {
        let expected: NSAppearance.Name
        switch name {
        case "aqua": expected = .aqua
        case "darkAqua": expected = .darkAqua
        case "vibrantLight": expected = .vibrantLight
        case "vibrantDark": expected = .vibrantDark
        default: throw Discrepancy("Unknown reference appearance \(name).")
        }
        guard let appearance = NSAppearance(named: expected), appearance.name == expected else {
            throw Discrepancy("AppKit could not supply \(expected.rawValue) on this Mac.")
        }
        self.name = name
        self.appearance = appearance
    }

    func observe(_ window: NSWindow?) throws {
        guard let window, let content = window.contentView, let controller = window.contentViewController,
            controller.viewIfLoaded === content
        else { throw Discrepancy("Expected a reference window with a mounted controller.") }
        fixtures.append(Fixture(window: window, content: content, controller: controller))
        try check()
    }

    func check() throws {
        guard let window = fixtures.last?.window, let content = window.contentView else { return }
        guard window.effectiveAppearance.name == appearance.name,
            content.effectiveAppearance.name == appearance.name
        else { throw Discrepancy("Fixture \(count) did not use \(name) in its window and content.") }
    }

    func requireReleased(timeout: Duration = .seconds(2)) async throws {
        guard !fixtures.isEmpty else { throw Discrepancy("No reference fixtures were observed.") }
        let deadline = ContinuousClock.now + timeout
        while let index = fixtures.firstIndex(where: \.retained) {
            guard ContinuousClock.now < deadline else {
                throw Discrepancy("Fixture \(index + 1) still retains a window, content view or controller.")
            }
            try await Task.sleep(for: .milliseconds(10))
        }
    }
}

extension DesktopMonitor {
    func mount(_ controller: NSViewController, size: NSSize) throws -> AppKitHost {
        let host = try AppKitHost(controller, size: size)
        try audit?.observe(controller.view.window)
        return host
    }

    func mount(window: NSWindow) throws -> AppKitHost {
        let host = try AppKitHost(window: window)
        try audit?.observe(window)
        return host
    }
}
