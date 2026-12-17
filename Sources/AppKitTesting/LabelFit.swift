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
        get throws { try measureLabel(includingLayout: false).fits }
    }

    /// A single measurement of a readable static NSTextField. Sizes are in
    /// label points. Rectangles are in host content coordinates.
    public struct TextLayout: Equatable, Sendable {
        /// AppKit's intrinsic size, including its current wrapping preferences.
        public let intrinsicContentSize: NSSize
        /// Can be NSView.noIntrinsicMetric when the label has no intrinsic width.
        public var intrinsicWidth: CGFloat { intrinsicContentSize.width }
        /// Native cell estimate at this width for wrapping text, without a line limit.
        public let requiredSize: NSSize
        public var requiredHeight: CGFloat { requiredSize.height }
        /// Whether the full content fits the label's bounds and line limit.
        public let fits: Bool
        public let frame: NSRect
        public let visibleRect: NSRect
        /// Includes clipping at the host boundary. Ignores sibling occlusion.
        public var isClippedByAncestors: Bool { visibleRect != frame }
        /// Layout estimate only. Overlays and actual drawing are outside its scope.
        public var isFullyVisible: Bool { fits && !frame.isEmpty && !isClippedByAncestors }
        /// False when the cell measures as fitting. Otherwise unknown. A standard
        /// label exposes no rendered glyph range to distinguish ellipsis from clipping.
        public var isTruncated: Bool? { fits ? false : nil }
    }

    /// Remeasures this same label. Read again after layout or content changes.
    public var textLayout: TextLayout {
        get throws {
            guard let layout = try measureLabel(includingLayout: true).layout else {
                throw AppKitTestError(.unsupported, "The label has no layout.")
            }
            return layout
        }
    }

    private func measureLabel(includingLayout: Bool) throws -> LabelFit {
        let (host, node) = try live()
        return try host.checkedObservation {
            guard node.role == .staticText, let label = node.view as? NSTextField,
                let cell = label.cell as? NSTextFieldCell, type(of: cell) == NSTextFieldCell.self,
                item === label || item === cell
            else {
                throw AppKitTestError(.unsupported, "Text fit requires a native static text label.")
            }
            let root = includingLayout ? try host.context().root : nil
            let first = try LabelFit(label, cell: cell, item: item, root: root)
            _ = try live()
            guard try LabelFit(label, cell: cell, item: item, root: root) == first else {
                throw AppKitTestError(.stale, "The label layout changed during measurement.")
            }
            // Resolving the scope reads accessibility children. Their
            // getters can resize or restyle a still-identical label.
            _ = try live()
            if let root {
                guard first.placement == LabelPlacement(label, in: root) else {
                    throw AppKitTestError(.stale, "The label moved during the final scope check.")
                }
                // Both intrinsicContentSize and visibleRect can change the tree.
                _ = try live()
            }
            try first.confirm(label, cell: cell, item: item)
            if let root, first.placement?.region.stillApplies(to: label, in: root) != true {
                throw AppKitTestError(.stale, "The label or its clipping changed after intrinsic sizing.")
            }
            return first
        }
    }
}

private struct LabelPlacement: Equatable {
    let intrinsic: NSSize
    let region: ViewRegion

    @MainActor init(_ label: NSTextField, in root: NSView) {
        intrinsic = label.intrinsicContentSize
        region = ViewRegion(label, in: root)
    }
}

@MainActor
private struct LabelFit: @MainActor Equatable {
    let placement: LabelPlacement?
    var layout: Element.TextLayout? {
        guard let placement else { return nil }
        return Element.TextLayout(
            intrinsicContentSize: placement.intrinsic, requiredSize: required,
            fits: fits, frame: placement.region.frame, visibleRect: placement.region.visible)
    }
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

    init(_ label: NSTextField, cell: NSTextFieldCell, item: any NSAccessibilityProtocol, root: NSView?) throws
    {
        try Self.requireReadable(label, cell: cell, item: item)
        placement = root.map { LabelPlacement(label, in: $0) }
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
