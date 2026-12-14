import AppKit

/// The initial responder deliberately owns no text.
private final class StartView: NSView {
    override var acceptsFirstResponder: Bool { true }
}

@MainActor
final class CaretPane {
    let root = NSView(frame: NSRect(x: 0, y: 0, width: 500, height: 240))
    let target: NSView
    let start: NSView = StartView()
    let layout: CaretLayout

    var editor: NSTextView? {
        (target as? NSTextField)?.currentEditor() as? NSTextView ?? target as? NSTextView
    }

    init(_ layout: CaretLayout) {
        self.layout = layout
        let font: NSFont =
            switch layout.typeface {
            case .mono: .monospacedSystemFont(ofSize: layout.size, weight: .regular)
            case .regular: .systemFont(ofSize: layout.size)
            case .bold: .boldSystemFont(ofSize: layout.size)
            }
        let alignment: NSTextAlignment =
            switch layout.alignment {
            case .left: .left
            case .center: .center
            case .right: .right
            }
        if layout.control == .field {
            let field = NSTextField(string: layout.initial)
            if layout.scroll {
                field.usesSingleLineMode = true
                field.cell?.wraps = false
                field.cell?.isScrollable = true
            }
            field.frame = layout.frame
            field.alignment = alignment
            field.font = font
            field.isAutomaticTextCompletionEnabled = false
            target = field
        } else {
            let area = NSTextView(usingTextLayoutManager: layout.control == .textKit2)
            area.isRichText = false
            area.isVerticallyResizable = false
            area.textContainer?.widthTracksTextView = true
            area.font = font
            area.frame = layout.frame
            area.string = layout.initial
            area.alignment = alignment
            area.isAutomaticTextCompletionEnabled = false
            area.isAutomaticSpellingCorrectionEnabled = false
            // A Writing Tools window can open between the click and the key.
            area.writingToolsBehavior = .none
            target = area
        }
        target.setAccessibilityLabel("Local note")
        target.setAccessibilityIdentifier("note")
        root.addSubview(target)
        start.setAccessibilityElement(false)
        root.addSubview(start)
    }
}
