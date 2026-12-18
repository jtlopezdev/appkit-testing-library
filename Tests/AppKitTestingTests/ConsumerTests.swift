import AppKit
import AppKitTesting
import Testing

@MainActor
struct ConsumerTests {
    @Test func unchangedFrameDoesNotProveFit() throws {
        let title = "Result Ready"
        let label = NSTextField(labelWithString: title)
        label.lineBreakMode = .byTruncatingTail
        let button = NSButton(title: "Save", target: nil, action: nil)
        let root = NSView()
        root.addSubview(label)
        root.addSubview(button)
        let host = try AppKitHost(root)
        defer { host.close() }
        label.frame = NSRect(x: 0, y: 0, width: 24, height: 28)
        button.frame = NSRect(x: 24, y: 0, width: 80, height: 28)
        let caption = try host.staticText(title)
        let save = try host.button("Save")
        let small = try caption.textLayout
        #expect(small.availableSize == label.bounds.size)
        #expect(small.fitEstimate == .exceedsAvailableSpace)
        #expect(small.description.contains("available=\(label.bounds.size)"))
        #expect(small.description.contains("required=\(small.requiredSize)"))
        #expect(small.description.contains("intrinsic=\(small.intrinsicContentSize)"))
        #expect(small.description.contains("estimate=exceedsAvailableSpace"))
        #expect(small.description.contains("clippedByAncestors=false"))
        #expect(small.description.contains("truncated=unknown"))
        #expect(!small.description.contains(title))
        #expect(small.intrinsicContentSize == label.intrinsicContentSize)
        #expect(small.intrinsicWidth > small.frame.width)
        #expect(!small.fitsWithoutClipping)
        #expect(small.isTruncated == nil)
        #expect(!small.isClippedByAncestors)
        #expect(try !caption.overlaps(save))
        label.sizeToFit()
        let large = try caption.textLayout
        #expect(large.fitEstimate == .fits)
        #expect(large.fitsWithoutClipping)
        #expect(large.isTruncated == false)
        #expect(try caption.overlaps(save))
        try host.resize(to: NSSize(width: 40, height: 80))
        let clipped = try caption.textLayout
        #expect(clipped.fitEstimate == .fits)
        #expect(clipped.description.contains("clippedByAncestors=true"))
        #expect(clipped.isClippedByAncestors)
        #expect(!clipped.fitsWithoutClipping)
        #expect(large.fitsWithoutClipping)
        label.removeFromSuperview()
        expectFailure(.stale) { _ = try caption.textLayout }
        expectFailure(.stale) { _ = try save.overlaps(caption) }
    }

    @Test func aScaledLabelHasDifferentAvailableAndHostedSizes() throws {
        let label = NSTextField(labelWithString: "Result Ready")
        let root = NSView()
        root.addSubview(label)
        let host = try AppKitHost(root)
        defer { host.close() }
        label.frame = NSRect(x: 30, y: 20, width: 200, height: 32)
        label.setBoundsSize(NSSize(width: 20, height: 32))
        let layout = try host.staticText("Result Ready").textLayout
        #expect(layout.frame == label.frame)
        #expect(layout.availableSize == NSSize(width: 20, height: 32))
        #expect(layout.requiredSize.width < layout.frame.width)
        #expect(layout.requiredSize.width > layout.availableSize.width)
        #expect(layout.fitEstimate == .exceedsAvailableSpace)
        #expect(!layout.fitsWithoutClipping)
        #expect(layout.isTruncated == nil)
    }

    @Test func wrappedHeightIgnoresTheLineLimit() throws {
        let title = "Search results for the selected document"
        let label = NSTextField(wrappingLabelWithString: title)
        let root = NSView()
        root.addSubview(label)
        let host = try AppKitHost(root)
        defer { host.close() }
        label.frame = NSRect(x: 0, y: 0, width: 75, height: 22)
        label.maximumNumberOfLines = 1
        let caption = try host.staticText(title)
        let limited = try caption.textLayout
        #expect(limited.requiredHeight > 22)
        label.frame.size.height = limited.requiredHeight
        #expect(try caption.textLayout.fitEstimate == .exceedsLineLimit)
        #expect(try !caption.textLayout.fits)
        label.maximumNumberOfLines = 0
        #expect(try caption.textLayout.fitsWithoutClipping)
    }

    @Test func shortcutsEnforceSubroleUniquenessAndIdentity() throws {
        let root = NSView()
        let plain = NSTextField()
        let search = NSSearchField()
        let other = NSSearchField()
        for field in [plain, search, other] { field.setAccessibilityLabel("Find") }
        root.addSubview(plain)
        root.addSubview(search)
        let host = try AppKitHost(root)
        defer { host.close() }
        let first = try host.searchField("Find")
        #expect(first.atLookup.subrole == .searchField)
        expectFailure(.unsupported) { _ = try first.textLayout }
        expectFailure(.missing) { _ = try host.searchField("find") }
        root.addSubview(other)
        expectFailure(.ambiguous) { _ = try host.searchField("Find") }
        search.removeFromSuperview()
        expectFailure(.stale) { _ = try first.isFocused }
        let replacement = try host.searchField("Find")
        #expect(replacement.atLookup.name == "Find")
    }

    @Test func announcementsRetainDuplicatesAndRespectWindowLifetime() throws {
        let first = NSView()
        let second = NSView()
        let host = try AppKitHost(first)
        defer { host.close() }
        let neighbor = try AppKitHost(second)
        defer { neighbor.close() }
        let recorder = AnnouncementRecorder()
        #expect(recorder.requestCount == 0)
        let window = try #require(first.window)
        recorder.record(window, "No matches")
        recorder.record(try #require(second.window), "Other")
        recorder.record(window, "No matches")
        recorder.record(window, "No matches")
        recorder.record(window, "Result Ready")
        let messages = try recorder.messages(in: host)
        #expect(messages == ["No matches", "No matches", "No matches", "Result Ready"])
        #expect(try recorder.messages(in: neighbor) == ["Other"])
        #expect(recorder.requestCount == 5)
        let snapshot = try recorder.requests(in: host)
        #expect(snapshot.map(\.message) == messages)
        #expect(snapshot.allSatisfy { $0.priority == nil })
        let announce = recorder.recordWithPriority
        announce(window, "private", .high)
        announce(try #require(second.window), "private", .medium)
        announce(window, "private", .low)
        #expect(recorder.requestCount == 8)
        #expect(snapshot.count == 4)
        let current = try recorder.requests(in: host)
        #expect(current.map(\.priority) == [nil, nil, nil, nil, .high, .low])
        #expect(try recorder.requests(in: neighbor).map(\.priority) == [nil, .medium])
        #expect(try recorder.messages(in: host) == messages + ["private", "private"])
        #expect(!String(reflecting: current).contains("private"))
        host.close()
        expectFailure(.closed) { _ = try recorder.messages(in: host) }
        expectFailure(.closed) { _ = try recorder.requests(in: host) }
    }

    @Test func diagnosticsShowFocusAndActionsWithoutFixtureStrings() throws {
        let field = NSSearchField()
        field.setAccessibilityLabel("secret label")
        field.setAccessibilityIdentifier("secret id")
        let root = NSView()
        root.addSubview(field)
        root.addSubview(NSTextField(labelWithString: "secret feedback"))
        let host = try AppKitHost(root)
        defer { host.close() }
        let element = try host.searchField("secret label")
        try element.focus()
        try host.typePrintableASCII("secret")
        let report = try host.failureReport()
        #expect(report.contains("AXSearchField"))
        #expect(report.contains("focused=true"))
        #expect(report.contains("editable=true"))
        #expect(report.contains("frame="))
        #expect(report.contains("focus"))
        #expect(report.contains("typePrintableASCII"))
        #expect(!report.contains("secret"))
        try host.checkIsolation()
    }

    @Test func diagnosticsDistinguishTheTargetFromAnotherFocusedSearchField() throws {
        let requested = NSSearchField()
        let other = NSSearchField()
        let root = NSView()
        for (field, name) in [(requested, "private request"), (other, "private other")] {
            field.setAccessibilityLabel(name)
            root.addSubview(field)
        }
        let host = try AppKitHost(root)
        defer { host.close() }
        let target = try host.searchField("private request")
        try host.searchField("private other").focus()
        let report = try host.failureReport(for: target)
        let lines = report.split(separator: "\n")
        let actual = try #require(lines.first { $0.hasPrefix("Actual focus: AXSearchField #") })
        let subject = try #require(lines.first { $0.hasPrefix("Target: AXSearchField #") })
        #expect(subject.contains("enabled=true focused=false editable=true"))
        #expect(!subject.contains(actual.dropFirst("Actual focus: ".count)))
        #expect(!report.contains("private"))
        requested.removeFromSuperview()
        let replacement = NSSearchField()
        replacement.setAccessibilityLabel("private request")
        root.addSubview(replacement)
        let stale = try host.failureReport(for: target)
        #expect(stale.contains("Target: stale"))
        #expect(!stale.contains("private"))
    }
}

extension ConsumerTests {
    @Test func actualTruncationUsesOnlyTheExistingTextKitOneLayout() throws {
        let text = NSTextView(usingTextLayoutManager: false)
        text.isVerticallyResizable = false
        text.isHorizontallyResizable = false
        text.string = "The quick brown fox jumps over the lazy dog"
        let host = try AppKitHost(text, size: NSSize(width: 90, height: 64))
        defer { host.close() }
        let container = try #require(text.textContainer)
        container.maximumNumberOfLines = 1
        container.lineBreakMode = .byTruncatingTail
        let area = try host.byRole(.textArea).exactlyOne()
        #expect(try area.hasTruncatedGlyphs == true)
        try host.resize(to: NSSize(width: 640, height: 64))
        #expect(try area.hasTruncatedGlyphs == false)
        try host.checkIsolation()
    }

    @Test func modernTextLayoutDoesNotFallBackToCompatibilityMode() throws {
        let text = NSTextView(usingTextLayoutManager: true)
        text.string = "Status"
        let host = try AppKitHost(text)
        defer { host.close() }
        let manager = try #require(text.textLayoutManager)
        let area = try host.byRole(.textArea).exactlyOne()
        #expect(try area.hasTruncatedGlyphs == nil)
        #expect(text.textLayoutManager === manager)
    }

    @Test func redactionIncludesCustomRolesAndHistoryIsLocalAndBounded() throws {
        let view = NSView()
        view.setAccessibilityElement(true)
        view.setAccessibilityRole(.init(rawValue: "secret role"))
        view.setAccessibilitySubrole(.init(rawValue: "secret subrole"))
        view.setAccessibilityLabel("secret")
        let host = try AppKitHost(view)
        defer { host.close() }
        let neighbor = try AppKitHost(NSView())
        defer { neighbor.close() }
        for _ in 0..<13 {
            expectFailure(.noFocus) { try host.typePrintableASCII("secret") }
        }
        let report = try host.failureReport()
        #expect(report.contains("<other>"))
        #expect(!report.contains("secret"))
        #expect(report.components(separatedBy: "typePrintableASCII").count == 13)
        #expect(try !neighbor.failureReport().contains("typePrintableASCII"))
        host.close()
        expectFailure(.closed) { _ = try host.failureReport() }
    }

    @Test func aVirtualButtonCannotUseItsParentForOverlap() throws {
        let root = NSView()
        root.setAccessibilityElement(true)
        root.setAccessibilityRole(.group)
        let approve = NSAccessibilityElement()
        approve.setAccessibilityRole(.button)
        approve.setAccessibilityLabel("Approve")
        approve.setAccessibilityParent(root)
        root.setAccessibilityChildren([approve])
        let host = try AppKitHost(root)
        defer { host.close() }
        let button = try host.button("Approve")
        let group = try host.byRole(.group).exactlyOne()
        expectFailure(.unsupported) { _ = try button.overlaps(group) }
        expectFailure(.unsupported) { _ = try group.overlaps(button) }
    }

    @Test func overlapsCannotMixHosts() throws {
        let first = try AppKitHost(NSTextField(labelWithString: "Status"))
        defer { first.close() }
        let second = try AppKitHost(NSTextField(labelWithString: "Status"))
        defer { second.close() }
        let left = try first.staticText("Status")
        let right = try second.staticText("Status")
        expectFailure(.invalidHost) { _ = try left.overlaps(right) }
    }
}

private final class HitCountingView: NSView {
    var hits = 0
    override func hitTest(_ point: NSPoint) -> NSView? {
        hits += 1
        return super.hitTest(point)
    }
}

extension ConsumerTests {
    @Test func comparingRectanglesDoesNotExecuteTrackingOrHitTests() throws {
        let root = HitCountingView()
        let one = NSTextField(labelWithString: "First")
        let two = NSTextField(labelWithString: "Second")
        for label in [one, two] {
            label.frame = NSRect(x: 20, y: 10, width: 100, height: 32)
            root.addSubview(label)
        }
        let host = try AppKitHost(root)
        defer { host.close() }
        let a = try host.staticText("First")
        let b = try host.staticText("Second")
        root.hits = 0
        #expect(try a.overlaps(b))
        #expect(root.hits == 0)
        try host.resize(to: NSSize(width: 16, height: 60))
        #expect(try !a.overlaps(b))
    }
}

extension ConsumerTests {
    @Test func diagnosticsIncludeRefusedButtonShortcutsOnceAndOmitTheirArguments() throws {
        let button = NSButton(title: "Secret", target: nil, action: nil)
        let host = try AppKitHost(button)
        defer { host.close() }
        let save = try host.button("Secret")
        expectFailure(.unsupported) { _ = try save.performKeyEquivalent(command: "é") }
        expectFailure(.unsupported) { _ = try save.performKeyEquivalent(.return, modifiers: .capsLock) }
        button.isEnabled = false
        expectFailure(.disabled) { _ = try save.performKeyEquivalent(.return) }
        let report = try host.failureReport()
        #expect(report.components(separatedBy: "performKeyEquivalent").count == 4)
        #expect(!report.contains("Secret"))
        #expect(!report.contains("é"))
    }
}

extension ConsumerTests {
    @Test func commonQueriesRejectMissingAndDuplicateNamesAndKeepTheOriginalIdentity() throws {
        let button = NSButton(title: "Save", target: nil, action: nil)
        let label = NSTextField(labelWithString: "Save")
        let root = NSView()
        root.addSubview(button)
        root.addSubview(label)
        let host = try AppKitHost(root)
        defer { host.close() }
        let save = try host.button("Save")
        let status = try host.staticText("Save")
        #expect(save.atLookup.role == .button)
        #expect(status.atLookup.role == .staticText)
        expectFailure(.missing) { _ = try host.button("save") }
        expectFailure(.missing) { _ = try host.staticText("save") }
        root.addSubview(NSButton(title: "Save", target: nil, action: nil))
        root.addSubview(NSTextField(labelWithString: "Save"))
        expectFailure(.ambiguous) { _ = try host.button("Save") }
        expectFailure(.ambiguous) { _ = try host.staticText("Save") }
        expectFailure(.ambiguous) { _ = try save.isFocused }
        expectFailure(.ambiguous) { _ = try status.textLayout }
        button.removeFromSuperview()
        label.removeFromSuperview()
        expectFailure(.stale) { _ = try save.isFocused }
        expectFailure(.stale) { _ = try status.textLayout }
        #expect(try host.button("Save").atLookup.name == "Save")
        #expect(try host.staticText("Save").atLookup.name == "Save")
    }
}
