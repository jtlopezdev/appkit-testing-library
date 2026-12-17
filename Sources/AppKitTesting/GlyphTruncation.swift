// SPDX-FileCopyrightText: 2026 AppKitTesting contributors
// SPDX-License-Identifier: MPL-2.0

import AppKit

extension Element {
    /// Whether TextKit 1 reports a truncated glyph range in this NSTextView's
    /// text container. A false result does not rule out clipping or text beyond
    /// the container. Returns nil for other elements, including static labels
    /// and TextKit 2 views. Never requests a switch to compatibility mode.
    /// Rechecks the attributed text, container settings, exclusion path
    /// shapes and truncated ranges.
    /// A change detected during inspection throws `.stale`.
    public var hasTruncatedGlyphs: Bool? {
        get throws {
            let (host, node) = try live()
            return try host.checkedObservation {
                guard node.role == .textArea, let view = node.view as? NSTextView,
                    view === item, view.textLayoutManager == nil
                else { return nil }
                guard AccessibilityAttributes(item).allowsValue else {
                    throw AppKitTestError(.unsupported, "Glyph inspection requires readable text.")
                }
                guard view.textLayoutManager == nil,
                    let container = view.textContainer, let manager = container.layoutManager,
                    let storage = manager.textStorage
                else {
                    return nil
                }
                // An accessibility callback can reflow text without replacing the
                // view, container or manager, even during the last identity check.
                let content = NSAttributedString(attributedString: storage)
                let size = container.size
                let limit = container.maximumNumberOfLines
                let mode = container.lineBreakMode
                let padding = container.lineFragmentPadding
                // NSBezierPath is mutable. An app can edit and reinstall
                // the same instance while changing every line fragment.
                let exclusions = container.exclusionPaths.map(\.cgPath)
                @MainActor func confirm() throws {
                    _ = try resolve(in: host, traversal: host.traversal(checkingValueOf: item))
                    guard view.textLayoutManager == nil, view.textContainer === container,
                        container.layoutManager === manager, manager.textStorage === storage
                    else { throw AppKitTestError(.stale, "The text container or layout manager changed.") }
                    guard storage.isEqual(to: content), container.size == size,
                        container.maximumNumberOfLines == limit, container.lineBreakMode == mode,
                        container.lineFragmentPadding == padding,
                        container.exclusionPaths.map(\.cgPath) == exclusions
                    else { throw AppKitTestError(.stale, "Text or layout changed during glyph inspection.") }
                }
                let first = Self.truncatedRanges(manager, in: container)
                try confirm()
                guard Self.truncatedRanges(manager, in: container) == first else {
                    throw AppKitTestError(.stale, "Glyph truncation changed during layout.")
                }
                try confirm()
                return !first.isEmpty
            }
        }
    }

    private static func truncatedRanges(_ manager: NSLayoutManager, in container: NSTextContainer)
        -> [NSRange]
    {
        manager.ensureLayout(for: container)
        let range = manager.glyphRange(for: container)
        var ranges: [NSRange] = []
        manager.enumerateLineFragments(forGlyphRange: range) { _, _, owner, line, _ in
            guard owner === container, line.length > 0 else { return }
            let truncated = manager.truncatedGlyphRange(inLineFragmentForGlyphAt: line.location)
            if truncated.location != NSNotFound && truncated.length > 0 { ranges.append(truncated) }
        }
        return ranges
    }
}
