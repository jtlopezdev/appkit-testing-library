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
    try field.get().focus()
    try host.typeText("red")
    #expect(try field.get().value == "red")
    if timing == .afterIncrementalSearch {
        _ = try await pending.wait(timeout: .seconds(5))
        #expect(lookup.started == ["red"])
    } else if timing == .wholeString {
        #expect(lookup.started.isEmpty)
    }

    try host.pressKey(.return)
    #expect(try pending.get().value == "Searching for red")
    #expect(lookup.started == ["red"])

    // Finish the request in the local stand-in. The same query is valid again.
    lookup.finish()
    #expect(try host.getByRole(.staticText, name: "Found red").value == "Found red")
    #expect(try field.get().hasFocus())
    try host.pressKey(.return)
    #expect(lookup.started == ["red", "red"])
    #expect(try pending.get().value == "Searching for red")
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
