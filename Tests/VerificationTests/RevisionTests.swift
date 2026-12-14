import Testing

struct RevisionTests {
    @Test func aLostLineMovementCanStillSaveExactlyTheRightText() throws {
        let cases = Fault.allCases.filter { $0.workflow == .revision }.map(expected)
        try #require(cases.count == 7)
        let healthy = try #require(cases.first)
        let missed = try #require(cases.first { $0.fault == .missedLineStart })
        #expect(cases.allSatisfy { $0.checks.count == 40 })
        #expect(healthy.checks.contains(Check("heading.collapse", "0+0")))
        #expect(healthy.checks.contains(Check("heading.step", "6+0")))
        #expect(healthy.checks.contains(Check("heading.tail", "6+1")))
        #expect(healthy.checks.contains(Check("heading.back", "0+7")))
        #expect(healthy.checks.contains(Check("heading.down", "7+0")))
        #expect(healthy.checks.contains(Check("find.down", "0+7")))
        #expect(healthy.checks.contains(Check("doc.line", "15+0")))
        #expect(healthy.checks.contains(Check("doc.last", "15+5")))
        #expect(missed.checks.contains(Check("doc.line", "20+0")))
        #expect(missed.checks.contains(Check("doc.last", "20+0")))
        #expect(healthy.checks.contains(Check("revision.receipt", "Published 1 Log | Hi")))
        #expect(missed.checks.suffix(10) == healthy.checks.suffix(10))
        let changed = zip(missed.checks, healthy.checks).filter { $0 != $1 }
        #expect(changed.map { $0.0.key } == ["doc.line", "doc.last"])
    }

    @Test func anInventedReleaseOrMissingShortcutOfferFailsEvenWhenTheTextMatches() throws {
        let hidden = simulated(.hidden)
        let visible = simulated(.visible)
        let index = try #require(hidden.firstIndex { $0.fault == .revisionHealthy })
        let trace = try #require(hidden[index].checks.firstIndex { $0.key == "doc.trace" })
        let original = try #require(hidden[index].checks[trace].value)
        let events = original.split(separator: " ")
        #expect(events.compactMap(\.first) == Array(repeating: Character("D"), count: 8) + Array("DUDU"))
        let changed = Check("doc.trace", original + " U126/146/63232/63232")
        var local = hidden
        var external = visible
        local[index].checks[trace] = changed
        external[index].checks[trace] = changed
        #expect(throws: Discrepancy.self) { try compare(hidden: local, visible: external) }
        let route = try #require(visible[index].revisionRoute)
        try #require(route.count == 10)
        for missing in route.indices {
            external = visible
            external[index].revisionRoute?.remove(at: missing)
            #expect(throws: Discrepancy.self) { try compare(hidden: hidden, visible: external) }
        }
        local = hidden
        local[index].revisionRoute = route
        #expect(throws: Discrepancy.self) { try compare(hidden: local, visible: visible) }
    }

    @Test func anInactiveEditorCanInterceptTheHeadingsNavigation() throws {
        let local = try #require(expectedRevisionRoute(.revisionHealthy, .hidden))
        let external = try #require(expectedRevisionRoute(.revisionHealthy, .visible))
        #expect(local.contains(Check("heading.start", "3+0")))
        #expect(external.contains(Check("heading.start", "3+0")))
        #expect(local.contains(Check("heading.intercepts", "0")))
        #expect(external.contains(Check("heading.intercepts", "1")))
        #expect(local.contains(Check("heading.edit", "!Log")))
        #expect(external.contains(Check("heading.edit", "Log!")))
        #expect(local.contains(Check("heading.moved", "0+0")))
        #expect(external.contains(Check("heading.moved", "3+0")))
        for key in ["other.offers", "focused.offers"] {
            #expect(local.contains(Check(key, "None")))
            let value = try #require(external.first { $0.key == key }?.value)
            #expect(value.split(separator: " ").count == 8)
        }
    }
}
