import AppKit
import AppKitTesting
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
    try #require(try input.isFocused)
    try host.typePrintableASCII("red")
    let typed = try field.read()
    #expect(typed.value == "red")
    if timing == .afterIncrementalSearch {
        _ = try await pending.wait(timeout: .seconds(5))
        #expect(lookup.started == ["red"])
    } else if timing == .wholeString {
        #expect(lookup.started.isEmpty)
    }

    try host.pressKey(.return)
    let firstSearch = try pending.read()
    #expect(firstSearch.value == "Searching for red")
    #expect(lookup.started == ["red"])

    // Finish the request in the local stand-in. The same query is valid again.
    lookup.finish()
    let results = try host.byRole(.staticText, name: "Found red").read()
    #expect(results.value == "Found red")
    #expect(try field.exactlyOne().isFocused)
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
    private var pending: String?

    @objc func request(_ sender: NSSearchField) {
        let query = sender.stringValue
        guard pending != query else { return }
        pending = query
        started.append(query)
        status.stringValue = "Searching for \(query)"
    }

    func finish() {
        guard let pending else { return }
        self.pending = nil
        status.stringValue = "Found \(pending)"
    }
}
