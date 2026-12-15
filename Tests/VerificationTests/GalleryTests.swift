import Testing

struct GalleryTests {
    @Test func modifiedClicksPreserveTheAnchorAndOpenTheIntendedItem() throws {
        let runs = Fault.allCases.filter { $0.workflow == .gallery }.map(expected)
        #expect(runs.count == 8)
        let control = try #require(runs.first)
        var keys = ["a.count", "b.count", "c.count", "d.count"]
        for step in ["initial", "single", "range", "toggle", "option", "double", "compare"] {
            keys += ["selection", "preview", "open", "comparison", "events", "counts"].map { step + "." + $0 }
        }
        keys.append("windows.mouse")
        #expect(runs.allSatisfy { $0.checks.map(\.key) == keys })
        #expect(control.checks.contains(Check("single.selection", "A")))
        #expect(control.checks.contains(Check("range.selection", "A B C")))
        #expect(control.checks.contains(Check("toggle.selection", "A C")))
        #expect(control.checks.contains(Check("option.selection", "A C")))
        #expect(control.checks.contains(Check("option.preview", "Preview D")))
        #expect(control.checks.contains(Check("double.open", "Opened 1 C")))
        #expect(control.checks.contains(Check("compare.comparison", "Compare B with C")))
        #expect(control.checks.contains(Check("compare.counts", "8 down, 8 up, 0 AX")))
    }

    @Test func matchingEffectsDoNotExcuseTwoSingleClicksOrAMissingWindowRoute() throws {
        let hidden = simulated(.hidden)
        let visible = simulated(.visible)
        let index = try #require(hidden.firstIndex { $0.fault == .galleryHealthy })
        let event = try #require(hidden[index].checks.firstIndex { $0.key == "double.events" })
        let singles = Check(
            "double.events",
            "C D1/0/0/1.0/60.0/28.0 U1/0/0/0.0/60.0/28.0 D1/0/0/1.0/60.0/28.0 U1/0/0/0.0/60.0/28.0")
        var local = hidden
        var external = visible
        local[index].checks[event] = singles
        external[index].checks[event] = singles
        #expect(throws: Discrepancy.self) { try compare(hidden: local, visible: external) }
        for count in [nil, "0", "7", "9"] {
            external = visible
            external[index].windowMouseDowns = count
            #expect(throws: Discrepancy.self) { try compare(hidden: hidden, visible: external) }
        }
    }
}
