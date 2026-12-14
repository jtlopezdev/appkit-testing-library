import Testing

struct ShortcutTests {
    @Test func losingCommandSDoesNotDisableClickingSave() {
        let checks = expected(.missingSaveKey).checks
        #expect(checks.contains(Check("save.effect", "Not saved")))
        #expect(checks.contains(Check("save.event", "None")))
        #expect(checks.contains(Check("click.effect", "Saved 1 memo")))
    }

    @Test func anAcceptedEscapeWithoutTheEffectMustStillBeDetected() {
        let differences = zip(expected(.shortcutsHealthy).checks, expected(.ignoredDismissal).checks)
            .compactMap { $0 == $1 ? nil : $1 }
        #expect(differences == [Check("escape.effect", "Open")])
    }

    @Test func neitherMissingModifiersNorASwappedRouteCanPassWithTheRightSavedDraft() throws {
        let hidden = simulated(.hidden)
        let visible = simulated(.visible)
        let index = try #require(hidden.firstIndex { $0.fault == .shortcutsHealthy })
        let event = try #require(hidden[index].checks.firstIndex { $0.key == "copy.event" })
        var local = hidden
        var external = visible
        for wrong in ["1/16/115/83", "1/18/83/83", "1/18/115/115"] {
            local[index].checks[event] = Check("copy.event", wrong)
            external[index].checks[event] = local[index].checks[event]
            #expect(throws: Discrepancy.self) { try compare(hidden: local, visible: external) }
        }

        for route in [nil, "1 link, 0 intercepted", "1 link, 1 intercepted"] {
            external = visible
            external[index].linkRoute = route
            #expect(throws: Discrepancy.self) { try compare(hidden: hidden, visible: external) }
        }
        local = hidden
        local[index].linkRoute = visible[index].linkRoute
        #expect(throws: Discrepancy.self) { try compare(hidden: local, visible: visible) }
    }
}
