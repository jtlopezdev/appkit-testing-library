import AppKit
import AppKitTesting
import Testing

extension ReferenceStudies.HiddenCaretTests {
    @Test func standaloneNoteExcludesWritingToolsOnBothEngines() throws {
        for id in ["new-44", "new-68"] {
            let layout = try #require(CaretLayout.all.first { $0.id == id })
            let pane = CaretPane(layout)
            let editor = try #require(pane.target as? NSTextView)
            #expect(editor.writingToolsBehavior == .none, "Unexpected text assistance for \(id)")
            #expect((editor.textLayoutManager != nil) == (layout.control == .textKit2))
            #expect(editor.string.utf16.elementsEqual(layout.initial.utf16))
        }
    }

    @Test func compareCenterPlacementsInFreshEditors() async throws {
        let monitor = DesktopMonitor()
        defer { monitor.stop() }
        var placements: [LocalPlacement] = []
        for layout in CaretLayout.all {
            await Task.yield()
            guard case .accepted(let exact) = try place(layout, stable: false) else {
                throw Discrepancy("The exact center was unavailable in \(layout.id).")
            }
            try monitor.check()
            let guarded = try place(layout, stable: true)
            try monitor.check()
            let result = LocalPlacement(id: layout.id, exact: exact, guarded: guarded)
            try layout.check(result)
            placements.append(result)
        }
        if let path = ProcessInfo.processInfo.environment["APPKIT_TESTING_CARET_EXPORT"] {
            try JSONEncoder().encode(placements).write(to: URL(fileURLWithPath: path), options: .atomic)
        }
    }

    private func place(_ layout: CaretLayout, stable: Bool) throws -> CaretDecision {
        let pane = CaretPane(layout)
        let host = try AppKitHost(pane.root, size: pane.root.bounds.size)
        defer { host.close() }
        let window = try #require(pane.root.window)
        try #require(window.makeFirstResponder(pane.start))
        let query = host.byRole(
            layout.control == .field ? .textField : .textArea, name: "Local note", identifier: "note")
        let target = try query.exactlyOne()
        try #require(!target.atLookup.isFocused && window.firstResponder === pane.start)
        try #require(target.atLookup.value?.utf16.elementsEqual(layout.initial.utf16) == true)
        func observe() throws -> (Int, String) {
            let editor = try #require(pane.editor)
            let value = try #require(try query.read().value)
            let selection = try target.textSelection()
            try #require(window.firstResponder === editor)
            try #require(try target.hasFocusNow())
            try #require(!editor.hasMarkedText() && editor.selectedRanges.count == 1)
            try #require(selection.range == editor.selectedRange() && selection.range.length == 0)
            try #require(value.utf16.elementsEqual(editor.string.utf16))
            try #require(pane.target.frame == layout.frame)
            if layout.control != .field {
                try #require((editor.textLayoutManager != nil) == (layout.control == .textKit2))
            }
            try host.checkIsolation()
            return (selection.range.location, value)
        }
        if stable {
            do { try target.placeCaretAtCenter(requiringStableIndex: true) } catch let error
                as AppKitTestError where error.reason == .notHittable
            {
                // A refusal does not justify a new request or a following key.
                let editor = try #require(pane.editor)
                try #require(window.firstResponder === editor && !editor.hasMarkedText())
                try #require(try target.hasFocusNow())
                try #require(editor.string.utf16.elementsEqual(layout.initial.utf16))
                try #require(try query.read().value?.utf16.elementsEqual(layout.initial.utf16) == true)
                try host.checkIsolation()
                return .refused
            }
        } else {
            try target.placeCaretAtCenter()
        }
        let (offset, original) = try observe()
        try #require(original.utf16.elementsEqual(layout.initial.utf16))
        try host.typePrintableASCII("x")
        let (end, edited) = try observe()
        return .accepted(CaretEdit(offset: offset, value: edited, end: end))
    }
}
