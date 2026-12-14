import AppKit

func keySignature(_ event: NSEvent) -> String {
    let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask).rawValue >> 16
    let characters = event.characters?.utf16.map(String.init).joined(separator: "+") ?? "-"
    let ignoring = event.charactersIgnoringModifiers?.utf16.map(String.init).joined(separator: "+") ?? "-"
    return "\(event.keyCode)/\(flags)/\(characters)/\(ignoring)"
}
