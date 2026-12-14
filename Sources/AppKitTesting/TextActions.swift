// SPDX-FileCopyrightText: 2026 AppKitTesting contributors
// SPDX-License-Identifier: MPL-2.0

import AppKit

extension Element {
    /// Sends Select All once to this editable control's focused text editor.
    /// Checks the full selection and unchanged native and accessible text
    /// in UTF-16. A partial selection or a new marked range can throw after
    /// the command. This method does not request focus.
    /// Use a visible test to check Command-A, menu validation or dispatch.
    public func selectAllText() throws {
        let (host, node) = try activationTarget()
        try requireSelectionAccess(to: node, in: host)
        guard let original = try node.readValue() else {
            throw AppKitTestError(.unsupported, "The control does not expose its text.")
        }
        let editor = try selectionEditor(for: node, in: host, checkingCenter: false, matching: original)
        try host.deliver { editor.selectAll(nil) }
        try verifySelection(NSRange(location: 0, length: original.utf16.count), in: editor, text: original)
    }

    /// Focuses a plain text field or plain text view if needed. Asks
    /// its live NSTextView for the insertion index at the hit-tested center,
    /// then requests one collapsed selection if the accessible and native
    /// contents still match in UTF-16. Does not send a mouse event.
    /// Verifies a single caret without marked text in the same document.
    /// On failure the editor may already have committed an earlier edit
    /// or received the selection request.
    /// Check textSelection() and the effect of subsequent input. Use visible
    /// tests for mouse handlers, tracking, rich text and input methods.
    /// A real click can resolve a character or line boundary differently.
    /// Use `placeCaretAtCenterIfStable()` to check nearby points.
    public func placeCaretAtCenter() throws {
        try requestCenterCaret(requiringStableIndex: false)
    }

    /// Places the caret as in `placeCaretAtCenter()` after checking the
    /// four side midpoints and four corners of a one-point
    /// square centered on the hit in window coordinates. Each point must be
    /// visible in the active editor, fall within the insertion line's vertical
    /// extent and give the same insertion index. Refuses the empty line
    /// after a final line break, explicit direction controls, and text
    /// mixing right-to-left letters with left-to-right letters or numbers.
    /// Ambiguity throws `.notHittable` before the selection request.
    /// Obtaining focus can already have selected text or committed a prior edit.
    /// This samples layout. It cannot predict mouse handling or window routing.
    public func placeCaretAtCenterIfStable() throws {
        try requestCenterCaret(requiringStableIndex: true)
    }

    // A visual boundary can have two logical positions. Digits can form a
    // separate run among right-to-left letters even without a Latin letter.
    // Use Unicode bidirectional classes to include letters across scripts.
    private func hasCompetingDirections(_ text: String) -> Bool {
        if text.unicodeScalars.contains(where: { $0.properties.isBidiControl }) { return true }
        guard text.range(of: #"[\p{bc=R}\p{bc=AL}]"#, options: .regularExpression) != nil else {
            return false
        }
        return text.range(of: #"[\p{bc=L}\p{bc=EN}\p{bc=AN}]"#, options: .regularExpression) != nil
    }

    private func requestCenterCaret(requiringStableIndex: Bool) throws {
        let (host, node) = try activationTarget()
        try requireSelectionAccess(to: node, in: host)
        let view = try node.editableView()
        try requirePlainText(view)
        func center() -> NSPoint {
            view.convert(NSPoint(x: view.bounds.midX, y: view.bounds.midY), to: nil)
        }
        let start = center()
        if !node.focused { try focus(requiringCenterHit: true) }
        let editor = try selectionEditor(for: node, in: host, checkingCenter: true)
        let point = editor.convert(start, from: nil)
        guard center() == start, editor.visibleRect.contains(point) else {
            throw AppKitTestError(.notHittable, "The center moved or missed the active text editor.")
        }
        let original = editor.string
        if requiringStableIndex && hasCompetingDirections(original) {
            throw AppKitTestError(
                .notHittable,
                "The text contains competing directions or direction controls. Check the visible click.")
        }
        let selection = editor.selectedRange()
        func confirmEditor(beforeDelivery: Bool = false) throws {
            let (_, current) = try activationTarget()
            func confirmFocus() throws {
                guard current.focused, try host.context().window.firstResponder === editor else {
                    throw AppKitTestError(.noFocus, "The editor lost focus during insertion point lookup.")
                }
            }
            if beforeDelivery {
                guard
                    try selectionEditor(for: current, in: host, checkingCenter: true, matching: original)
                        === editor
                else {
                    throw AppKitTestError(.noFocus, "The text control changed editors.")
                }
            } else {
                try requireSelectionAccess(to: current, in: host)
                // A shared field editor can still be first responder for
                // another control. Do not inspect the new client's selection.
                try confirmFocus()
                try requirePlainText(current.editableView(), editor: editor)
                try requireSingleRange(in: editor)
            }
            try confirmFocus()
            guard editor.string.utf16.elementsEqual(original.utf16), editor.selectedRange() == selection
            else {
                throw AppKitTestError(.stale, "The editor changed during insertion point lookup.")
            }
            guard center() == start, editor.convert(start, from: nil) == point,
                editor.visibleRect.contains(point)
            else { throw AppKitTestError(.notHittable, "The insertion point moved during lookup.") }
        }
        let index = editor.characterIndexForInsertion(at: point)
        // Never ask a new field client to interpret its predecessor's range.
        try confirmEditor()
        guard index >= 0, index <= original.utf16.count,
            original.utf16.index(original.utf16.startIndex, offsetBy: index).samePosition(in: original) != nil
        else {
            throw AppKitTestError(.rejected, "The editor did not report a valid character boundary.")
        }
        let range = NSRange(location: index, length: 0)
        let proposed = editor.selectionRange(forProposedRange: range, granularity: .selectByCharacter)
        guard proposed == range else {
            throw AppKitTestError(.rejected, "The editor changed the proposed insertion range.")
        }
        // Changing alignment can move the insertion index without moving
        // the view or changing a single character.
        try confirmEditor()
        if requiringStableIndex {
            // A terminal break creates an extra line without a character.
            // Its rectangle can contain every sample while a real click
            // chooses a position on the preceding line.
            if index == original.utf16.count, original.last?.isNewline == true {
                throw AppKitTestError(
                    .notHittable, "The center falls after the final line break. Check the visible click.")
            }
            // A whole neighborhood below the last line can report the end
            // of the document. A mouse-down in TextKit 1 can still land
            // inside that line. Check its vertical extent independently.
            let window = try host.context().window
            let rect = editor.firstRect(forCharacterRange: range, actualRange: nil)
            try confirmEditor()
            let line = editor.convert(window.convertFromScreen(rect), from: nil)
            let offsets: [CGFloat] = [-0.5, 0, 0.5]
            for dx in offsets {
                for dy in offsets where dx != 0 || dy != 0 {
                    let nearby = NSPoint(x: start.x + dx, y: start.y + dy)
                    let sample = editor.convert(nearby, from: nil)
                    guard editor.visibleRect.contains(sample),
                        sample.y >= line.minY, sample.y < line.maxY
                    else {
                        throw AppKitTestError(
                            .notHittable,
                            "A point near the center missed the editor or its text line. Check the visible click."
                        )
                    }
                    let candidate = editor.characterIndexForInsertion(at: sample)
                    try confirmEditor()
                    guard candidate == index else {
                        throw AppKitTestError(
                            .notHittable,
                            "The insertion index changes near the center. Check this click in a visible test."
                        )
                    }
                }
            }
        }
        guard editor.characterIndexForInsertion(at: point) == index else {
            throw AppKitTestError(.notHittable, "Text layout changed under the center point.")
        }
        try confirmEditor(beforeDelivery: true)
        try host.deliver(requiringMouseInput: true) {
            editor.setSelectedRange(range, affinity: .downstream, stillSelecting: false)
        }
        try verifySelection(range, in: editor, text: original)
    }

    private func verifySelection(_ range: NSRange, in editor: NSTextView, text: String) throws {
        let reported = try readTextSelection()
        // Marked text can replace several characters on the next commit,
        // even if the editor and accessibility agree on a collapsed caret.
        guard reported.selection.range == range, reported.value.utf16.elementsEqual(text.utf16),
            !editor.hasMarkedText(), editor.selectedRanges.count == 1, editor.selectedRange() == range,
            editor.string.utf16.elementsEqual(text.utf16)
        else { throw AppKitTestError(.rejected, "The editor did not retain the requested text selection.") }
        let (host, current) = try live()
        guard current.focused, try host.context().window.firstResponder === editor else {
            throw AppKitTestError(.rejected, "The editor lost focus during selection.")
        }
    }

    private func requirePlainText(_ view: NSView, editor: NSTextView? = nil) throws {
        guard !(view is NSSearchField), !(view is NSComboBox),
            (view as? NSTextField)?.allowsEditingTextAttributes != true,
            (editor ?? view as? NSTextView)?.isRichText != true
        else {
            throw AppKitTestError(.unsupported, "Use a plain text field or plain text view.")
        }
    }

    private func requireSingleRange(in editor: NSTextView) throws {
        guard editor.isSelectable, !editor.hasMarkedText(), editor.selectedRanges.count == 1 else {
            throw AppKitTestError(.unsupported, "Selection requires a single range without marked text.")
        }
    }

    private func selectionEditor(
        for node: Node, in host: AppKitHost, checkingCenter: Bool, matching original: String? = nil
    ) throws -> NSTextView {
        let view = try node.editableView()
        let mount = try host.context()
        guard node.focused, let editor = mount.window.firstResponder as? NSTextView,
            editor === view || (view as? NSTextField)?.currentEditor() === editor
        else { throw AppKitTestError(.noFocus, "The original text control must own the active editor.") }
        func requireSingleSelection() throws {
            if checkingCenter { try requirePlainText(view, editor: editor) }
            guard node.focused, mount.window.firstResponder === editor else {
                throw AppKitTestError(.noFocus, "The editor lost focus.")
            }
            try requireSingleRange(in: editor)
        }
        try requireSingleSelection()
        // Resolve the original scope after inspecting control targets and
        // before confirming the responder chain, just as for a press.
        guard node.focused else { throw AppKitTestError(.noFocus, "The editor lost focus.") }
        let responder = try mount.contentResponder(for: .commit) {
            // The editor can load another record during action validation.
            // A zero-length selection alone cannot expose different text.
            let reported = original == nil ? nil : try node.readValue()
            if checkingCenter { try requireCenterHit(of: node, in: host) }
            let (_, current) = try activationTarget()
            try requireSelectionAccess(to: current, in: host)
            _ = try current.editableView()
            try requireSingleSelection()
            if let original {
                guard let reported else {
                    throw AppKitTestError(.unsupported, "The control does not expose its text.")
                }
                guard reported.utf16.elementsEqual(original.utf16),
                    editor.string.utf16.elementsEqual(original.utf16)
                else { throw AppKitTestError(.stale, "The editor and accessible text no longer agree.") }
            }
        }
        guard responder === editor, node.focused else {
            throw AppKitTestError(.noFocus, "The active editor changed during selection validation.")
        }
        return editor
    }
}
