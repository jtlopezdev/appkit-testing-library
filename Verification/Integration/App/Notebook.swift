// SPDX-FileCopyrightText: 2026 AppKitTesting contributors
// SPDX-License-Identifier: MPL-2.0

import AppKit

private struct Card: Codable {
    var title: String
    var owner: String
    var revision: Int
}

@main
@MainActor
final class Notebook: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private var pendingSave: Int?
    private var card = Card(title: "atlas", owner: "kim", revision: 0)
    private var file: URL!
    private var fault = ""
    private let window = NotebookWindow(
        contentRect: NSRect(x: 0, y: 0, width: 448, height: 330),
        styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
    private let tags = TagEditor()
    private let title = NSTextField(labelWithString: "")
    private let owner = NSTextField(labelWithString: "")
    private let status = NSTextField(labelWithString: "")
    private let indicator = SaveIndicator(frame: NSRect(x: 379, y: 285, width: 32, height: 24))
    private var editor: Details?

    static func main() {
        let application = NSApplication.shared
        let delegate = Notebook()
        application.delegate = delegate
        application.setActivationPolicy(.regular)
        withExtendedLifetime(delegate) { application.run() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        do {
            let environment = ProcessInfo.processInfo.environment
            if let token = environment["NOTEBOOK_TOKEN"] {
                guard let id = UUID(uuidString: token) else { throw CocoaError(.fileReadInvalidFileName) }
                let directory = URL(
                    fileURLWithPath: "/private/tmp/Notebook-" + id.uuidString, isDirectory: true)
                file = directory.appendingPathComponent("card.json")
                fault = environment["NOTEBOOK_CASE"] ?? ""
            } else {
                let support = try FileManager.default.url(
                    for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
                file = support.appendingPathComponent("local.appkittesting.notebook/card.json")
            }
            if FileManager.default.fileExists(atPath: file.path) {
                card = try JSONDecoder().decode(Card.self, from: Data(contentsOf: file))
            }
        } catch {
            NSApp.presentError(error)
            NSApp.terminate(nil)
            return
        }

        installMenu()
        let root = NSViewController()
        root.view = NSView(frame: NSRect(x: 0, y: 0, width: 448, height: 330))
        root.addChild(tags)
        tags.view.setFrameOrigin(NSPoint(x: 12, y: 0))
        root.view.addSubview(tags.view)
        for (field, id, y) in [
            (title, "cardTitle", 284), (owner, "cardOwner", 251), (status, "saveState", 218),
        ] {
            field.frame = NSRect(x: 36, y: y, width: 320, height: 26)
            field.setAccessibilityIdentifier(id)
            root.view.addSubview(field)
        }
        title.font = .boldSystemFont(ofSize: 20)
        let edit = NSButton(title: "Edit details", target: self, action: #selector(editDetails))
        edit.frame = NSRect(x: 30, y: 173, width: 150, height: 34)
        root.view.addSubview(edit)
        indicator.setAccessibilityElement(true)
        indicator.setAccessibilityRole(.image)
        indicator.setAccessibilityLabel("Save indicator")
        indicator.setAccessibilityIdentifier("indicator")
        root.view.addSubview(indicator)
        displayCard()
        window.delegate = self
        window.onOrderOut = { [weak self] in self?.pendingSave = nil }
        window.title = "Notebook"
        window.isReleasedWhenClosed = false
        window.contentViewController = root
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }

    private func displayCard() {
        title.stringValue = card.title
        owner.stringValue = card.owner
        status.stringValue = card.revision == 0 ? "Draft" : "Saved \(card.revision)"
        indicator.saved = card.revision > 0 && fault != "stalePaint"
    }

    private func installMenu() {
        let bar = NSMenu()
        func menu(_ name: String) -> NSMenu {
            let item = NSMenuItem()
            bar.addItem(item)
            let group = NSMenu(title: name)
            item.submenu = group
            return group
        }
        menu("Notebook").addItem(
            withTitle: "Quit Notebook", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let card = menu("Card")
        let item = card.addItem(withTitle: "Edit details", action: #selector(editDetails), keyEquivalent: "e")
        item.target = self
        let edit = menu("Edit")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        NSApp.mainMenu = bar
    }

    @objc private func editDetails() {
        guard editor == nil else { return }
        pendingSave = nil
        let details = Details(card, incorrectFocus: fault == "wrongFocus")
        editor = details
        details.isCurrent = { [weak self, weak details] in
            guard let self, let details else { return false }
            return self.editor === details && self.window.attachedSheet === details.sheet
                && details.sheet.sheetParent === self.window
        }
        details.commit = { [weak self] draft in
            guard let self else { return }
            var persisted = draft
            if fault == "staleWrite" { persisted.owner = card.owner }
            try FileManager.default.createDirectory(
                at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(persisted).write(to: file, options: .atomic)
            // Only a new successful write can arm feedback. A late sheet completion
            // must never resurrect an announcement cancelled during dismissal.
            pendingSave = draft.revision
            card = draft
            displayCard()
        }
        window.beginSheet(details.sheet) { [weak self] response in
            guard let self else { return }
            self.editor = nil
            guard response == .OK else {
                self.pendingSave = nil
                return
            }
            self.scheduleSaveAnnouncement()
        }
    }

    func windowDidBecomeKey(_ notification: Notification) {
        scheduleSaveAnnouncement()
    }

    func windowDidEndSheet(_ notification: Notification) {
        scheduleSaveAnnouncement()
    }

    func applicationWillResignActive(_ notification: Notification) { pendingSave = nil }
    func applicationWillHide(_ notification: Notification) { pendingSave = nil }
    func windowDidResignKey(_ notification: Notification) { pendingSave = nil }
    func windowWillMiniaturize(_ notification: Notification) { pendingSave = nil }
    func windowWillClose(_ notification: Notification) { pendingSave = nil }

    private func scheduleSaveAnnouncement() {
        guard let revision = pendingSave else { return }
        // Let AppKit finish the focus transition. Several notifications can precede one save.
        DispatchQueue.main.async { [weak self] in
            guard let self, self.pendingSave == revision, self.card.revision == revision,
                self.editor == nil, self.window.attachedSheet == nil,
                NSApp.isActive, !NSApp.isHidden, !self.window.isMiniaturized,
                self.window.isVisible, self.window.isKeyWindow
            else { return }
            self.pendingSave = nil
            self.window.announceFeedback(self.status.stringValue)
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

// A parent that is already non-key can be ordered out without losing key again.
@MainActor
private final class NotebookWindow: NSWindow {
    var onOrderOut: (() -> Void)?

    override func orderOut(_ sender: Any?) {
        onOrderOut?()
        super.orderOut(sender)
    }
}

@MainActor
private final class SaveIndicator: NSView {
    var saved = false { didSet { needsDisplay = true } }

    override func draw(_ dirtyRect: NSRect) {
        let ink =
            saved
            ? NSColor(srgbRed: 0.03, green: 0.75, blue: 0.29, alpha: 1)
            : NSColor(srgbRed: 0.86, green: 0.12, blue: 0.16, alpha: 1)
        ink.setFill()
        NSBezierPath(rect: bounds).fill()
    }
}

@MainActor
private final class Details: NSObject {
    var isCurrent: (() -> Bool)?
    let sheet = FeedbackSheet(
        contentRect: NSRect(x: 0, y: 0, width: 380, height: 214),
        styleMask: [.titled], backing: .buffered, defer: false)
    var commit: ((Card) throws -> Void)?
    private let title: NSTextField
    private let owner: NSTextField
    private let message = NSTextField(labelWithString: "")
    private let revision: Int

    init(_ card: Card, incorrectFocus: Bool) {
        title = NSTextField(string: card.title)
        owner = NSTextField(string: card.owner)
        revision = card.revision
        super.init()
        sheet.title = "Edit details"
        sheet.isReleasedWhenClosed = false
        let root = NSView(frame: NSRect(x: 0, y: 0, width: 380, height: 214))
        for (name, field, y) in [("Title", title, 160), ("Owner", owner, 115)] {
            let label = NSTextField(labelWithString: name)
            label.frame = NSRect(x: 20, y: y, width: 76, height: 24)
            root.addSubview(label)
            field.frame = NSRect(x: 100, y: y, width: 252, height: 26)
            field.setAccessibilityLabel(name)
            field.isAutomaticTextCompletionEnabled = false
            root.addSubview(field)
        }
        message.frame = NSRect(x: 24, y: 74, width: 332, height: 24)
        root.addSubview(message)
        let save = NSButton(title: "Save", target: self, action: #selector(saveDetails))
        save.frame = NSRect(x: 254, y: 22, width: 104, height: 34)
        save.keyEquivalent = "\r"
        root.addSubview(save)
        let cancel = NSButton(title: "Cancel", target: self, action: #selector(cancelDetails))
        cancel.frame = NSRect(x: 136, y: 22, width: 104, height: 34)
        cancel.keyEquivalent = "\u{1b}"
        root.addSubview(cancel)
        sheet.contentView = root
        sheet.autorecalculatesKeyViewLoop = false
        title.nextKeyView = owner
        owner.nextKeyView = save
        save.nextKeyView = cancel
        cancel.nextKeyView = title
        sheet.initialFirstResponder = incorrectFocus ? owner : title
    }

    @objc private func saveDetails() {
        sheet.cancelFeedback()
        let name = title.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else {
            message.stringValue = "Enter a title"
            sheet.makeFirstResponder(title)
            sheet.announceFeedback(message.stringValue)
            return
        }
        guard let commit else { return }
        do {
            try commit(Card(title: name, owner: owner.stringValue, revision: revision + 1))
            sheet.sheetParent?.endSheet(sheet, returnCode: .OK)
        } catch {
            message.stringValue = "Unable to save"
            let phrase = message.stringValue
            let submittedOwner = owner.stringValue
            sheet.afterReturn { [weak self] in
                guard let self, isCurrent?() == true,
                    NSApp.isActive, !NSApp.isHidden, NSApp.keyWindow === sheet,
                    sheet.isKeyWindow, sheet.isVisible,
                    title.window === sheet, owner.window === sheet, message.window === sheet,
                    title.stringValue.trimmingCharacters(in: .whitespacesAndNewlines) == name,
                    owner.stringValue == submittedOwner, message.stringValue == phrase
                else { return }
                sheet.announceFeedback(phrase)
            }
        }
    }

    @objc private func cancelDetails() {
        sheet.cancelFeedback()
        sheet.sheetParent?.endSheet(sheet, returnCode: .cancel)
    }
}

// Let AppKit finish restoring the field editor before announcing a failed Return save.
@MainActor
private final class FeedbackSheet: NSWindow {
    private var dispatchingReturn = false
    private var pending: (@MainActor () -> Void)?

    func cancelFeedback() {
        pending = nil
    }

    func afterReturn(_ action: @escaping @MainActor () -> Void) {
        guard dispatchingReturn else {
            action()
            return
        }
        pending = action
    }

    override func resignKey() {
        cancelFeedback()
        super.resignKey()
    }

    override func sendEvent(_ event: NSEvent) {
        switch event.type {
        case .keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown, .scrollWheel:
            cancelFeedback()
        default: break
        }
        let outer = dispatchingReturn
        let isReturn = event.type == .keyDown && (event.keyCode == 36 || event.keyCode == 76)
        dispatchingReturn = isReturn
        super.sendEvent(event)
        dispatchingReturn = outer
        if isReturn {
            let action = pending
            pending = nil
            action?()
        }
    }
}
