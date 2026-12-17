// SPDX-FileCopyrightText: 2026 AppKitTesting contributors
// SPDX-License-Identifier: MPL-2.0

import AppKit

extension Element {
    /// Whether a static NSTextField label has room for its full text at the
    /// current width, height and line limit. Uses native cell sizing, so
    /// wrapping is allowed and tightening may make this estimate conservative.
    /// Check geometry separately for clipping by ancestors. This cannot verify
    /// rendered pixels. Unsupported controls and unreadable labels throw.
    public var textFits: Bool {
        get throws {
            let (host, node) = try live()
            return try host.checkedObservation {
                guard node.role == .staticText, let label = node.view as? NSTextField,
                    let cell = label.cell as? NSTextFieldCell, type(of: cell) == NSTextFieldCell.self,
                    item === label || item === cell
                else {
                    throw AppKitTestError(.unsupported, "Text fit requires a native static text label.")
                }
                let first = try LabelFit(label, cell: cell, item: item)
                _ = try live()
                guard try LabelFit(label, cell: cell, item: item) == first else {
                    throw AppKitTestError(.stale, "The label layout changed during measurement.")
                }
                // Resolving the scope reads accessibility children. Their
                // getters can resize or restyle a still-identical label.
                _ = try live()
                try first.confirm(label, cell: cell, item: item)
                return first.fits
            }
        }
    }
}

@MainActor
private struct LabelFit: @MainActor Equatable {
    let bounds: NSRect
    let content: NSAttributedString
    let lineLimit: Int
    let lineBreakMode: NSLineBreakMode
    let singleLine: Bool
    let required: NSSize
    let fits: Bool

    private static func requireReadable(
        _ label: NSTextField, cell: NSTextFieldCell, item: any NSAccessibilityProtocol
    ) throws {
        guard AccessibilityAttributes(item).allowsValue, !label.isEditable, label.currentEditor() == nil
        else {
            throw AppKitTestError(.unsupported, "Text fit requires a readable, nonediting label.")
        }
        guard label.cell === cell, cell.controlView === label else {
            throw AppKitTestError(.stale, "The label changed its cell during measurement.")
        }
    }

    func confirm(_ label: NSTextField, cell: NSTextFieldCell, item: any NSAccessibilityProtocol) throws {
        try Self.requireReadable(label, cell: cell, item: item)
        guard label.maximumNumberOfLines == lineLimit, cell.lineBreakMode == lineBreakMode,
            cell.usesSingleLineMode == singleLine, cell.attributedStringValue.isEqual(to: content),
            label.bounds == bounds
        else {
            throw AppKitTestError(.stale, "The label changed during the final scope check.")
        }
    }

    init(_ label: NSTextField, cell: NSTextFieldCell, item: any NSAccessibilityProtocol) throws {
        try Self.requireReadable(label, cell: cell, item: item)
        bounds = label.bounds
        lineLimit = label.maximumNumberOfLines
        lineBreakMode = cell.lineBreakMode
        singleLine = cell.usesSingleLineMode
        guard let copy = cell.copy() as? NSTextFieldCell, copy !== cell else {
            throw AppKitTestError(.unsupported, "The label cell cannot be measured independently.")
        }
        // A detached copy can synthesize different default attributes.
        // Compare the live cell's content with the same cell on later reads.
        content = NSAttributedString(attributedString: cell.attributedStringValue)
        // A constrained measurement can already include an ellipsis. Measure
        // without the field's line limit, constraining only genuine wrapping.
        let column = NSRect(x: 0, y: 0, width: bounds.width, height: .greatestFiniteMagnitude)
        let wraps = !singleLine && [.byWordWrapping, .byCharWrapping].contains(lineBreakMode)
        required = wraps ? copy.cellSize(forBounds: column) : copy.cellSize
        let limit = singleLine ? 1 : lineLimit
        if limit > 0 {
            let lines = copy.stringValue.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
            guard lines.count <= limit, required.height <= cell.cellSize(forBounds: column).height else {
                fits = false
                return
            }
        }
        // A paragraph can override the field's wrapping mode. AppKit then
        // reports a constrained size even for text it would expand to show.
        guard required.width <= bounds.width, required.height <= bounds.height,
            !wraps || cell.expansionFrame(withFrame: bounds, in: label).isEmpty
        else {
            fits = false
            return
        }
        // AppKit can clamp the measured width even when a single glyph
        // overflows. Only inspect individual characters at that boundary.
        if wraps && required.width == bounds.width && copy.cellSize.width > bounds.width {
            let padding = copy.cellSize.width - content.size().width
            fits = Self.charactersFit(content, width: bounds.width - padding)
        } else {
            fits = true
        }
    }

    private static func charactersFit(_ text: NSAttributedString, width: CGFloat) -> Bool {
        var start = 0
        for character in text.string {
            let range = NSRange(location: start, length: character.utf16.count)
            if text.attributedSubstring(from: range).size().width > width { return false }
            start += range.length
        }
        return true
    }
}
