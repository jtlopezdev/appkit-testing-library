import AppKit
import AppKitTesting
import Testing

@MainActor
struct CaretNeighborhoodTests {
    nonisolated static let offsets = [
        NSPoint(x: -0.5, y: -0.5), NSPoint(x: -0.5, y: 0), NSPoint(x: -0.5, y: 0.5),
        NSPoint(x: 0, y: -0.5), NSPoint(x: 0, y: 0.5),
        NSPoint(x: 0.5, y: -0.5), NSPoint(x: 0.5, y: 0), NSPoint(x: 0.5, y: 0.5),
    ]

    @Test(arguments: offsets, [false, true])
    func noSelectionIfOneSampleDiffersEvenAfterTheEditorAcceptsTheProposal(
        _ difference: NSPoint, afterProposal: Bool
    ) throws {
        let editor = NeighborhoodEditor()
        editor.isRichText = false
        editor.font = .monospacedSystemFont(ofSize: 16, weight: .regular)
        editor.string = "note"
        let host = try AppKitHost(editor, size: NSSize(width: 240, height: 28))
        defer { host.close() }
        let handle = try host.byRole(.textArea).exactlyOne()
        try handle.focusForEditing(requiringCenterHit: true)
        editor.setSelectedRange(NSRange(location: 0, length: 2))
        let center = editor.convert(NSPoint(x: editor.bounds.midX, y: editor.bounds.midY), to: nil)
        editor.prepare()
        editor.different = NSPoint(x: center.x + difference.x, y: center.y + difference.y)
        editor.waitForProposal = afterProposal
        expectFailure(.notHittable) { try handle.placeCaretAtCenter(requiringStableIndex: true) }
        #expect(editor.conflicts == 1)
        #expect(editor.requests == 0)
        #expect(try handle.hasFocusNow())
        #expect(try handle.textSelection().text == "no")
        #expect(editor.selectedRange() == NSRange(location: 0, length: 2))
        #expect(editor.string == "note")
        try host.checkIsolation()
    }

    @Test func distancesAreInWindowPointsEvenUnderAScaledAncestor() throws {
        let root = NSView()
        let parent = NSView(frame: NSRect(x: 20, y: 28, width: 480, height: 56))
        parent.bounds.size = NSSize(width: 240, height: 28)
        root.addSubview(parent)
        let editor = NeighborhoodEditor(frame: parent.bounds)
        editor.isRichText = false
        editor.isVerticallyResizable = false
        editor.font = .monospacedSystemFont(ofSize: 16, weight: .regular)
        editor.string = "note"
        parent.addSubview(editor)
        let host = try AppKitHost(root)
        defer { host.close() }
        let target = try host.byRole(.textArea).exactlyOne()
        try target.focusForEditing(requiringCenterHit: true)
        let local = NSPoint(x: editor.bounds.midX, y: editor.bounds.midY)
        let center = editor.convert(local, to: nil)
        let nearby = NSPoint(x: center.x - 0.5, y: center.y)
        try #require(editor.convert(nearby, from: nil).x == local.x - 0.25)
        let initial = editor.selectedRange()
        editor.different = nearby
        editor.prepare()
        expectFailure(.notHittable) { try target.placeCaretAtCenter(requiringStableIndex: true) }
        #expect(editor.conflicts == 1)
        #expect(editor.requests == 0)
        #expect(editor.selectedRange() == initial)
        #expect(try target.hasFocusNow())
        try host.checkIsolation()
    }

    @Test func aClippedNeighborDoesNotCountEvenWhenTheCenterIsVisible() throws {
        let root = NSView()
        let crop = NSView(frame: NSRect(x: 50, y: 32, width: 120, height: 28))
        crop.clipsToBounds = true
        root.addSubview(crop)
        let editor = NSTextView(frame: NSRect(x: -119.75, y: 0, width: 240, height: 28))
        editor.isRichText = false
        editor.isVerticallyResizable = false
        editor.font = .monospacedSystemFont(ofSize: 16, weight: .regular)
        editor.string = "note"
        editor.alignment = .right
        crop.addSubview(editor)
        let host = try AppKitHost(root)
        defer { host.close() }
        let target = try host.byRole(.textArea).exactlyOne()
        try target.focusForEditing(requiringCenterHit: true)
        let mid = NSPoint(x: editor.bounds.midX, y: editor.bounds.midY)
        let left = NSPoint(x: mid.x - 0.5, y: mid.y)
        try #require(editor.visibleRect.contains(mid) && !editor.visibleRect.contains(left))
        try #require(
            editor.characterIndexForInsertion(at: mid) == editor.characterIndexForInsertion(at: left))
        let initial = editor.selectedRange()
        expectFailure(.notHittable) { try target.placeCaretAtCenter(requiringStableIndex: true) }
        #expect(editor.selectedRange() == initial)
        #expect(try target.hasFocusNow())
        try host.checkIsolation()
    }

    @Test func pointsAboveTheLineDoNotCountAsStable() throws {
        let editor = NeighborhoodEditor()
        editor.isRichText = false
        editor.font = .monospacedSystemFont(ofSize: 16, weight: .regular)
        editor.string = "note"
        let host = try AppKitHost(editor, size: NSSize(width: 240, height: 28))
        defer { host.close() }
        let field = try host.byRole(.textArea).exactlyOne()
        try field.focusForEditing()
        let initial = editor.selectedRange()
        editor.prepare()
        editor.lowerReportedLine = true
        expectFailure(.notHittable) { try field.placeCaretAtCenter(requiringStableIndex: true) }
        #expect(editor.requests == 0)
        #expect(editor.selectedRange() == initial)
        #expect(try field.hasFocusNow())
        try host.checkIsolation()
    }

    enum Change: CaseIterable {
        case focus, scope, enabled, contents, composition, selection
        var reason: AppKitTestError.Reason {
            switch self {
            case .focus: .noFocus
            case .scope, .contents, .selection: .stale
            case .enabled: .disabled
            case .composition: .unsupported
            }
        }
    }

    @Test(arguments: Change.allCases, [false, true])
    func recheckTheOriginalControlBeforeAskingForAnotherPoint(_ change: Change, onLine: Bool) throws {
        let root = NSView()
        let group = NSView(frame: NSRect(x: 10, y: 12, width: 284, height: 48))
        group.setAccessibilityElement(true)
        group.setAccessibilityRole(.group)
        let editor = NeighborhoodEditor(frame: NSRect(x: 10, y: 10, width: 240, height: 28))
        editor.isRichText = false
        editor.font = .monospacedSystemFont(ofSize: 16, weight: .regular)
        editor.string = "note"
        group.addSubview(editor)
        root.addSubview(group)
        let host = try AppKitHost(root)
        defer { host.close() }
        let parent = try host.byRole(.group).exactlyOne()
        let handle = try host.byRole(.textArea, within: parent).exactlyOne()
        try handle.focusForEditing()
        let initial = NSRange(location: 0, length: 0)
        editor.setSelectedRange(initial)
        let window = try #require(root.window)
        editor.prepare()
        editor.atLine = onLine
        editor.onNeighbor = {
            switch change {
            case .focus: _ = window.makeFirstResponder(nil)
            case .scope: root.addSubview(editor)
            case .selection: editor.setSelectedRange(NSRange(location: 2, length: 0))
            case .enabled: editor.isEditable = false
            case .contents:
                editor.string = "next"
                editor.setSelectedRange(initial)
            case .composition:
                editor.setMarkedText(
                    "note", selectedRange: initial, replacementRange: NSRange(location: 0, length: 4))
            }
        }
        expectFailure(change.reason) { try handle.placeCaretAtCenter(requiringStableIndex: true) }
        #expect(editor.onNeighbor == nil)
        #expect(editor.readsAfterChange == 0)
        #expect(editor.requests == 0)
        #expect(editor.string == (change == .contents ? "next" : "note"))
        #expect(editor.hasMarkedText() == (change == .composition))
        if change == .focus { #expect(window.firstResponder !== editor) }
        if change == .selection { #expect(editor.selectedRange() == NSRange(location: 2, length: 0)) }
        if change == .composition { #expect(editor.selectedRange() == initial) }
        try host.checkIsolation()
    }
}

private final class NeighborhoodEditor: NSTextView {
    private var recording = false
    private var proposed = false
    private var changed = false
    var different: NSPoint?
    var waitForProposal = false
    var atLine = false
    var lowerReportedLine = false
    var conflicts = 0
    var onNeighbor: (() -> Void)?
    var readsAfterChange = 0
    var requests = 0

    func prepare() { recording = true }

    override func characterIndexForInsertion(at point: NSPoint) -> Int {
        let value = super.characterIndexForInsertion(at: point)
        guard recording else { return value }
        if changed { readsAfterChange += 1 }
        let inWindow = convert(point, to: nil)
        if different == inWindow && (!waitForProposal || proposed) {
            conflicts += 1
            return value == 0 ? 1 : value - 1
        }
        if !atLine && point != NSPoint(x: bounds.midX, y: bounds.midY) {
            changeOnce()
        }
        return value
    }

    override func firstRect(forCharacterRange range: NSRange, actualRange: NSRangePointer?) -> NSRect {
        let line = super.firstRect(forCharacterRange: range, actualRange: actualRange)
        guard recording && proposed else { return line }
        if atLine { changeOnce() }
        return lowerReportedLine ? line.offsetBy(dx: 0, dy: -24) : line
    }

    private func changeOnce() {
        guard let change = onNeighbor else { return }
        onNeighbor = nil
        recording = false
        change()
        recording = true
        changed = true
    }

    override func selectionRange(forProposedRange range: NSRange, granularity: NSSelectionGranularity)
        -> NSRange
    {
        if recording { proposed = true }
        return super.selectionRange(forProposedRange: range, granularity: granularity)
    }

    override func setSelectedRange(_ range: NSRange, affinity: NSSelectionAffinity, stillSelecting: Bool) {
        if recording { requests += 1 }
        super.setSelectedRange(range, affinity: affinity, stillSelecting: stillSelecting)
    }
}
