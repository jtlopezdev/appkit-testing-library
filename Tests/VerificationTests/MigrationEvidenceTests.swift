// SPDX-FileCopyrightText: 2026 AppKitTesting contributors
// SPDX-License-Identifier: MPL-2.0

import AppKit
import AppKitTesting
import Testing

/// Each weaker assertion must still pass with the defect enabled.
/// Check the specific changed state, including native observations where available.
/// The optional foreground study uses the same fixtures outside the reference corpus.
@MainActor
struct MigrationEvidenceTests {
    @Test(arguments: [false, true])
    func completingASearchCanReplaceTheFieldWithoutChangingItsValue(replace: Bool) async throws {
        let panel = SearchPanel()
        let host = try AppKitHost(panel)
        defer { host.close() }
        let locator = host.byRole(.textField, name: "Filter", subrole: .searchField)
        let original = try locator.exactlyOne()
        let native = panel.field
        try original.focus()
        try host.typePrintableASCII("blue")
        try original.selectAllText()
        let selection = try original.textSelection
        try #require(selection.text == "blue")
        // Finish this specific update on a later main queue turn. No polling
        // for a value that was already present before the reply.
        await withCheckedContinuation { done in
            DispatchQueue.main.async {
                panel.complete(replace: replace)
                done.resume()
            }
        }
        try #require(try host.staticText("Ready").atLookup.value == "Ready")
        try #require(try locator.read().value == "blue")
        #expect((native === panel.field) == !replace)
        if replace {
            do {
                _ = try original.isFocused
                Issue.record("A replacement field inherited the original handle.")
            } catch let failure as AppKitTestError {
                #expect(failure.reason == .stale)
            }
        } else {
            #expect(try original.isFocused)
            #expect(try original.textSelection == selection)
        }
        try host.checkIsolation()
    }

    @Test(arguments: [false, true])
    func focusCanSurviveAResizeThatCollapsesTheSelection(collapse: Bool) throws {
        let panel = SearchPanel()
        let host = try AppKitHost(panel)
        defer { host.close() }
        let field = try host.searchField("Filter")
        try field.focus()
        try host.typePrintableASCII("blue")
        try field.selectAllText()
        let before = try field.textSelection
        try #require(before.text == "blue")
        let editor = try #require(panel.field.currentEditor())
        panel.collapseOnResize = collapse
        try host.resize(to: NSSize(width: 320, height: 120))
        try #require(try field.isFocused)
        try #require(panel.field.currentEditor() === editor)
        let after = try field.textSelection
        #expect(after.range == editor.selectedRange)
        #expect((after == before) == !collapse)
        try host.typePrintableASCII("x")
        let value = try host.searchField("Filter").atLookup.value
        #expect(value == (collapse ? "bluex" : "x"))
        #expect(value == panel.field.stringValue)
        try host.checkIsolation()
    }

    @Test(arguments: SaveFault.allCases)
    func savingOneOfSeveralIdenticallyNamedControls(_ fault: SaveFault) throws {
        let recorder = AnnouncementRecorder()
        let left = Records()
        let right = Records()
        let host = try AppKitHost(left)
        defer { host.close() }
        let neighbor = try AppKitHost(right)
        defer { neighbor.close() }
        left.connect(to: right, fault: fault, announce: recorder.recordWithPriority)
        defer { left.onSave = nil }

        for scope in [host, neighbor] {
            try #require(try scope.byRole(.button, name: "Save").all().count == 2)
        }
        let row = try host.byRole(.group, name: "Ada").exactlyOne()
        try host.byRole(.button, name: "Save", within: row).exactlyOne().press()
        try #require(try host.byRole(.staticText, name: "Saved", within: row).read().value == "Saved")
        try #require(try recorder.messages(in: host) == ["Saved"])
        let expectedLeft: [String] =
            switch fault {
            case .otherRow: ["Grace"]
            case .otherWindow: []
            default: ["Ada"]
            }
        #expect(left.saved == expectedLeft)
        #expect(right.saved == (fault == .otherWindow ? ["Ada"] : []))
        #expect(recorder.requestCount == (fault == .extraDestination ? 2 : 1))
        #expect(try recorder.messages(in: neighbor) == (fault == .extraDestination ? ["Saved"] : []))
        #expect(try recorder.requests(in: host).map(\.priority) == [fault == .wrongPriority ? .low : .high])
        try host.checkIsolation()
        try neighbor.checkIsolation()
    }

    @Test(arguments: [false, true])
    func individuallyFittingLabelsCanOverlap(overlap: Bool) throws {
        let root = LabelPair(overlap: overlap)
        let host = try AppKitHost(root)
        defer { host.close() }
        let status = try host.staticText("Ready")
        let date = try host.staticText("Today")
        try #require(try status.textLayout.isFullyVisible)
        try #require(try date.textLayout.isFullyVisible)
        #expect(root.first.frame.intersects(root.second.frame) == overlap)
        #expect(try status.overlaps(date) == overlap)
        // Keep the native accessibility reading separate from view geometry.
        let gap = root.second.accessibilityFrame().minX - root.first.accessibilityFrame().maxX
        print("MIGRATION  overlap=\(overlap) local accessibility gap=\(gap)")
        try host.checkIsolation()
    }

    @Test(arguments: [false, true])
    func aMinimumWidthRegressionCanLeaveTheRequestedBoundaryUnchanged(tooSmall: Bool) throws {
        let root = minimumPanel(tooSmall: tooSmall)
        let host = try AppKitHost(root)
        defer { host.close() }
        try host.resize(to: NSSize(width: 124, height: 150))
        try #require(try host.contentSize.width == 124)
        let actual = try host.requestContentSize(NSSize(width: 123, height: 150))
        #expect(actual == root.frame.size)
        #expect(actual.width == (tooSmall ? 123 : 124))
        try host.checkIsolation()
    }
}
