import AppKit

/// Navigation and editing keys sent directly to the window's current responder.
public enum Key: String, CaseIterable, Sendable {
    case tab, shiftTab, delete, escape, `return`
}

extension AppKitHost {
    /// Types printable US ASCII using local key-down and key-up events.
    /// Each event goes to the content's current first responder. App-level
    /// shortcuts and custom window event routing require a visible test.
    public func typeText(_ text: String) throws {
        try checkIsolation()
        let strokes = try text.map(Stroke.init(character:))
        for stroke in strokes { try send(stroke) }
    }

    /// Sends one editing key to the current responder without changing focus first.
    public func pressKey(_ key: Key) throws {
        try send(Stroke(key))
    }

    private func send(_ stroke: Stroke) throws {
        let mount = try context()
        let window = mount.window
        for type in [NSEvent.EventType.keyDown, .keyUp] {
            // Editing may end, transfer focus to another field, or leave the
            // content entirely during keyDown. Recheck before every delivery.
            if type == .keyUp && window.firstResponder === window { return }
            guard let responder = window.firstResponder as? NSView, responder.window === window,
                !responder.isHiddenOrHasHiddenAncestor,
                responder === mount.root || responder.isDescendant(of: mount.root)
            else {
                throw AppKitTestError(
                    .noFocus,
                    "No content view has focus. Call focus() or verify the action that should focus it.")
            }
            guard
                let event = NSEvent.keyEvent(
                    with: type, location: .zero, modifierFlags: stroke.flags,
                    timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                    context: nil, characters: stroke.characters,
                    charactersIgnoringModifiers: stroke.characters,
                    isARepeat: false, keyCode: stroke.code
                )
            else {
                throw AppKitTestError(.rejected, "AppKit declined to construct a keyboard event.")
            }
            if type == .keyDown {
                responder.keyDown(with: event)
            } else {
                responder.keyUp(with: event)
            }
            try checkIsolation()
        }
    }
}

private struct Stroke {
    let characters: String
    let code: UInt16
    let flags: NSEvent.ModifierFlags

    init(_ key: Key) {
        flags = key == .shiftTab ? .shift : []
        switch key {
        case .tab: (characters, code) = ("\t", 48)
        case .shiftTab: (characters, code) = ("\u{19}", 48)
        case .delete: (characters, code) = ("\u{7F}", 51)
        case .escape: (characters, code) = ("\u{1B}", 53)
        case .return: (characters, code) = ("\r", 36)
        }
    }

    init(character: Character) throws {
        guard character.isASCII, let entry = Self.ansi[character] else {
            throw AppKitTestError(
                .unsupported,
                "typeText supports printable US ASCII. Use pressKey for editing keys, or a real input source for composition."
            )
        }
        characters = String(character)
        code = entry.0
        flags = entry.1
    }

    // Hardware key codes for a US ANSI keyboard, grouped by physical row.
    private static let ansi: [Character: (UInt16, NSEvent.ModifierFlags)] = {
        let rows: [(String, String, [UInt16])] = [
            ("`1234567890-=", "~!@#$%^&*()_+", [50, 18, 19, 20, 21, 23, 22, 26, 28, 25, 29, 27, 24]),
            ("qwertyuiop[]\\", "QWERTYUIOP{}|", [12, 13, 14, 15, 17, 16, 32, 34, 31, 35, 33, 30, 42]),
            ("asdfghjkl;'", "ASDFGHJKL:\"", [0, 1, 2, 3, 5, 4, 38, 40, 37, 41, 39]),
            ("zxcvbnm,./", "ZXCVBNM<>?", [6, 7, 8, 9, 11, 45, 46, 43, 47, 44]),
        ]
        var keys: [Character: (UInt16, NSEvent.ModifierFlags)] = [" ": (49, [])]
        for (plain, shifted, codes) in rows {
            for (key, code) in zip(plain, codes) { keys[key] = (code, []) }
            for (key, code) in zip(shifted, codes) { keys[key] = (code, .shift) }
        }
        return keys
    }()
}
