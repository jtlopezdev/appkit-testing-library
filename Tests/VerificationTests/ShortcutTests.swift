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

    @Test func fieldCommitsAndButtonInputAreRequiredEvenWithTheRightTitle() throws {
        let hidden = simulated(.hidden)
        let visible = simulated(.visible)
        let proof = try Proof(hidden: hidden, visible: visible)
        let recorded = try proof.visibleRuns()
        for i in visible.indices where visible[i].fault.workflow == .shortcuts {
            let local = try #require(hidden[i].shortcutRoute)
            let external = try #require(visible[i].shortcutRoute)
            try #require(local.count == 6 && external.count == 6)
            #expect(recorded[i].shortcutRoute == external)
            #expect(proof.scenarios[i].hiddenShortcutRoute == local)
            #expect(proof.scenarios[i].visibleShortcutRoute == external)
            #expect(hidden[i].checks == visible[i].checks)
            #expect(local[2] == Check("review.commit", "0 commits"))
            #expect(external[2] == Check("review.commit", "1 commit memo"))
            if hidden[i].fault != .missingReviewKey {
                #expect(local[3] == Check("review.input", "Review editor 4+0 | 0 commits"))
                #expect(external[3] == Check("review.input", "Review window | 1 commit memo"))
            }
            #expect(local[4] == Check("escape.input", "Dismiss editor 4+0 | 0 commits"))
            #expect(external[4] == Check("escape.input", "Dismiss editor 0+4 | 1 commit memo"))
            for lane in [Lane.hidden, .visible] {
                let route = lane == .hidden ? local : external
                var runs = lane == .hidden ? hidden : visible
                for index in route.indices {
                    var changed = route
                    changed[index] = Check(route[index].key, "wrong")
                    runs[i].shortcutRoute = changed
                    #expect(throws: Discrepancy.self) { try validate(runs, lane: lane) }
                }
                for different in [nil, lane == .hidden ? external : local] {
                    runs[i].shortcutRoute = different
                    #expect(throws: Discrepancy.self) { try validate(runs, lane: lane) }
                }
            }
        }
    }
}
