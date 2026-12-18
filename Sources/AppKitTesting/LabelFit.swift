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
        get throws { try measureLabel(includingLayout: false).estimate == .fits }
    }

    /// A single measurement of a readable static NSTextField. Sizes are in
    /// label points. Rectangles are in host content coordinates.
    public struct TextLayout: Equatable, Sendable, CustomStringConvertible {
        /// The cell's sizing estimate before ancestor clipping. Neither failure
        /// establishes that AppKit drew an ellipsis. Unsupported reads throw.
        public enum FitEstimate: String, Sendable {
            /// The measured content fits the bounds and line limit.
            case fits
            /// The line limit failed, even if more height is also needed.
            case exceedsLineLimit
            /// The size, expansion or individual character check failed.
            case exceedsAvailableSpace
        }

        /// The label's bounds size. This can differ from the frame size in host points.
        public let availableSize: NSSize
        /// AppKit's intrinsic size, including its current wrapping preferences.
        public let intrinsicContentSize: NSSize
        /// Can be NSView.noIntrinsicMetric when the label has no intrinsic width.
        public var intrinsicWidth: CGFloat { intrinsicContentSize.width }
        /// Native cell estimate at this width for wrapping text, without a line limit.
        public let requiredSize: NSSize
        /// The estimated height in label points before applying the line limit.
        public var requiredHeight: CGFloat { requiredSize.height }
        /// The first failed sizing check, or an estimated fit.
        public let fitEstimate: FitEstimate
        /// Whether the content is estimated to fit the label's bounds and line limit.
        public var fits: Bool { fitEstimate == .fits }
        /// The label's full bounds converted to host coordinates.
        public let frame: NSRect
        /// The clipped frame in host coordinates, ignoring overlapping siblings.
        public let visibleRect: NSRect
        /// Includes clipping at the host boundary. Ignores sibling occlusion.
        public var isClippedByAncestors: Bool { visibleRect != frame }
        /// The text is estimated to fit and the nonempty frame is unclipped by
        /// ancestors. A transparent or covered label can pass this layout check.
        public var fitsWithoutClipping: Bool { fits && !frame.isEmpty && !isClippedByAncestors }
        /// Compatibility spelling of ``fitsWithoutClipping``. This does not verify visibility.
        public var isFullyVisible: Bool { fitsWithoutClipping }
        /// False when the cell measures as fitting. Otherwise unknown. A standard
        /// label exposes no rendered glyph range to distinguish ellipsis from clipping.
        public var isTruncated: Bool? { fits ? false : nil }

        /// Sizes, clipping and the fit estimate from this snapshot, without label text.
        public var description: String {
            "Label points: available=\(availableSize) intrinsic=\(intrinsicContentSize) required=\(requiredSize)"
                + " estimate=\(fitEstimate.rawValue) truncated=\(fits ? "false" : "unknown")"
                + "\nHost points: frame=\(frame) visible=\(visibleRect) clippedByAncestors=\(isClippedByAncestors)"
        }
    }

    /// Remeasures this same label. Read again after layout or content changes.
    /// A detected change to the cell, sizing options or clipping during
    /// measurement throws `.stale`. This is a sampled observation.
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
            if let root {
                _ = try live()
                guard first.placement == LabelPlacement(label, in: root) else {
                    throw AppKitTestError(.stale, "The label moved during the final scope check.")
                }
            }
            // Both layout getters and currentEditor() can change the tree or
            // revoke value access. Resolve the original query after those calls.
            try LabelFit.requireNoEditor(label)
            let responder = label.window?.firstResponder
            try live().1.confirmReadableText()
            try first.confirm(label, cell: cell)
            guard label.window?.firstResponder === responder else {
                throw AppKitTestError(.stale, "Focus changed during the final label check.")
            }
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

// The cell's attributed text and bounds alone do not determine its content
// rectangle. Capture the sizing inputs without calling intrinsicContentSize
// or visibleRect again after the final scope check.
private struct LabelStyle: Equatable {
    let lineLimit: Int
    let lineBreakMode: NSLineBreakMode
    let singleLine: Bool
    let preferredWidth: CGFloat
    let bordered: Bool
    let bezeled: Bool
    let bezelStyle: NSTextField.BezelStyle
    let drawsBackground: Bool
    let controlSize: NSControl.ControlSize
    let truncatesLastLine: Bool
    let tightens: Bool
    let strategy: NSParagraphStyle.LineBreakStrategy

    @MainActor init(_ label: NSTextField, cell: NSTextFieldCell) {
        lineLimit = label.maximumNumberOfLines
        lineBreakMode = cell.lineBreakMode
        singleLine = cell.usesSingleLineMode
        preferredWidth = label.preferredMaxLayoutWidth
        bordered = cell.isBordered
        bezeled = cell.isBezeled
        bezelStyle = cell.bezelStyle
        drawsBackground = cell.drawsBackground
        controlSize = cell.controlSize
        truncatesLastLine = cell.truncatesLastVisibleLine
        tightens = label.allowsDefaultTighteningForTruncation
        strategy = label.lineBreakStrategy
    }
}

@MainActor
private struct LabelFit: @MainActor Equatable {
    let placement: LabelPlacement?
    var layout: Element.TextLayout? {
        guard let placement else { return nil }
        return Element.TextLayout(
            availableSize: bounds.size, intrinsicContentSize: placement.intrinsic, requiredSize: required,
            fitEstimate: estimate, frame: placement.region.frame, visibleRect: placement.region.visible)
    }
    let bounds: NSRect
    let content: NSAttributedString
    let style: LabelStyle
    let required: NSSize
    let estimate: Element.TextLayout.FitEstimate

    static func requireNoEditor(_ label: NSTextField) throws {
        guard label.currentEditor() == nil else {
            throw AppKitTestError(.unsupported, "Text fit requires a nonediting label.")
        }
    }

    private static func requireLabel(_ label: NSTextField, cell: NSTextFieldCell) throws {
        guard !label.isEditable else {
            throw AppKitTestError(.unsupported, "Text fit requires a noneditable label.")
        }
        guard label.cell === cell, cell.controlView === label else {
            throw AppKitTestError(.stale, "The label changed its cell during measurement.")
        }
    }

    func confirm(_ label: NSTextField, cell: NSTextFieldCell) throws {
        try Self.requireLabel(label, cell: cell)
        let copy = try Self.detachedCopy(of: cell)
        guard LabelStyle(label, cell: cell) == style, copy.attributedStringValue.isEqual(to: content),
            label.bounds == bounds
        else {
            throw AppKitTestError(.stale, "The label changed during the final scope check.")
        }
    }

    // Reading attributedStringValue on an attached cell asks its control to
    // validate editing, which can reenter fixture code. Compare detached copies
    // throughout since their synthesized default attributes can differ.
    private static func detachedCopy(of cell: NSTextFieldCell) throws -> NSTextFieldCell {
        guard let copy = cell.copy() as? NSTextFieldCell, copy !== cell, copy.controlView == nil else {
            throw AppKitTestError(.unsupported, "The label cell cannot be measured independently.")
        }
        return copy
    }

    init(_ label: NSTextField, cell: NSTextFieldCell, item: any NSAccessibilityProtocol, root: NSView?) throws
    {
        try Self.requireNoEditor(label)
        guard AccessibilityAttributes(item).allowsValue else {
            throw AppKitTestError(.unsupported, "Text fit requires a readable label.")
        }
        try Self.requireLabel(label, cell: cell)
        placement = root.map { LabelPlacement(label, in: $0) }
        bounds = label.bounds
        style = LabelStyle(label, cell: cell)
        let copy = try Self.detachedCopy(of: cell)
        content = NSAttributedString(attributedString: copy.attributedStringValue)
        // A constrained measurement can already include an ellipsis. Measure
        // without the field's line limit, constraining only genuine wrapping.
        let column = NSRect(x: 0, y: 0, width: bounds.width, height: .greatestFiniteMagnitude)
        let wraps = !style.singleLine && [.byWordWrapping, .byCharWrapping].contains(style.lineBreakMode)
        required = wraps ? copy.cellSize(forBounds: column) : copy.cellSize
        let limit = style.singleLine ? 1 : style.lineLimit
        if limit > 0 {
            let lines = copy.stringValue.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
            guard lines.count <= limit, required.height <= cell.cellSize(forBounds: column).height else {
                estimate = .exceedsLineLimit
                return
            }
        }
        // A paragraph can override the field's wrapping mode. AppKit then
        // reports a constrained size even for text it would expand to show.
        guard required.width <= bounds.width, required.height <= bounds.height,
            !wraps || cell.expansionFrame(withFrame: bounds, in: label).isEmpty
        else {
            estimate = .exceedsAvailableSpace
            return
        }
        // AppKit can clamp the measured width even when a single glyph
        // overflows. Only inspect individual characters at that boundary.
        if wraps && required.width == bounds.width && copy.cellSize.width > bounds.width {
            let padding = copy.cellSize.width - content.size().width
            estimate =
                Self.charactersFit(content, width: bounds.width - padding)
                ? .fits : .exceedsAvailableSpace
        } else {
            estimate = .fits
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
