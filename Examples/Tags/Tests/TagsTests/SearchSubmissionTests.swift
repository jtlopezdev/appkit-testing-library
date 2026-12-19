import AppKit
import AppKitTesting
import AppKitTestingAssertions
import Testing

enum SearchTiming: CaseIterable {
    case wholeString, immediateReturn, afterIncrementalSearch
}

@Test(arguments: SearchTiming.allCases)
@MainActor
func submittingASearchStartsOneLookupWhileItIsPending(timing: SearchTiming) async throws {
    if timing == .afterIncrementalSearch {
        // Let queued main-thread work finish before starting the timed search.
        await withCheckedContinuation { continuation in
            DispatchQueue.main.async { continuation.resume() }
        }
    }
    let lookup = TagLookup()
    let search = NSSearchField()
    search.setAccessibilityLabel("Find tags")
    search.sendsWholeSearchString = timing == .wholeString
    search.sendsSearchStringImmediately = false
    search.cell?.sendsActionOnEndEditing = false
    search.target = lookup
    search.action = #selector(TagLookup.request)
    let view = NSStackView(views: [search, lookup.status])
    view.orientation = .vertical
    let host = try AppKitHost(view)
    defer { host.close() }

    let field = host.byRole(.textField, name: "Find tags", subrole: .searchField)
    let pending = host.byRole(.staticText, name: "Searching for red")
    let input = try await field.wait { $0.isEligibleForEditing && $0.value == "" }
    try input.focus()
    try host.requireUI("Find tags has focus before typing", try input.isFocused, on: input)
    try host.typePrintableASCII("red")
    let typed = try field.read()
    #expect(typed.value == "red")
    if timing == .afterIncrementalSearch {
        _ = try await pending.wait(timeout: .seconds(5))
        #expect(lookup.started == ["red"])
    } else if timing == .wholeString {
        #expect(lookup.started.isEmpty)
    }

    try host.requireUI("Find tags has focus before submission", try input.isFocused, on: input)
    try host.pressKey(.return)
    let firstSearch = try pending.read()
    #expect(firstSearch.value == "Searching for red")
    #expect(lookup.started == ["red"])

    // Leave the last character selected while the result arrives.
    try host.requireUI("Find tags has focus for selection", try input.isFocused, on: input)
    try host.pressKey(.rightArrow, modifiers: .command)
    try host.pressKey(.leftArrow, modifiers: .shift)
    let selected = try input.textSelection
    try #require(selected.text == "d")
    lookup.finish()
    let result = try host.staticText("Found red")
    let layout = try result.textLayout
    #expect(layout.fitsWithoutClipping, "\(layout)")
    #expect(result.atLookup.value == "Found red")
    #expect(lookup.feedback == ["Searching for red", "Found red"])
    // A fresh read can find an identical replacement. Check the original field too.
    #expect(try field.read().value == "red")
    try host.requireUI("Find tags retains focus after feedback", try input.isFocused, on: input)
    let remainingSelection = try input.textSelection
    #expect(remainingSelection == selected)

    // A later, deliberate submission of the same query is valid.
    try host.pressKey(.return)
    #expect(lookup.started == ["red", "red"])
    let secondSearch = try pending.read()
    #expect(secondSearch.value == "Searching for red")
    try host.checkIsolation()
}

@MainActor
private final class TagLookup: NSObject {
    let status = NSTextField(labelWithString: "Ready")
    var started: [String] = []
    private(set) var feedback: [String] = []
    private var pending: String?

    private func show(_ message: String) {
        feedback.append(message)
        status.stringValue = message
    }

    @objc func request(_ sender: NSSearchField) {
        let query = sender.stringValue
        guard pending != query else { return }
        pending = query
        started.append(query)
        show("Searching for \(query)")
    }

    func finish() {
        guard let pending else { return }
        self.pending = nil
        show("Found \(pending)")
    }
}
