import AppKitTesting
import Foundation
import Testing

/// The copyable example is compiled by the separate consumer package. The
/// machine-readable capability list must change with the public failure modes.
struct DiscoverabilityTests {
    private let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    @Test func readmeStartsWithTheTestedQuickstart() throws {
        let readme = try file("README.md")
        for name in ["CheckboxTests", "TagEditorTests"] {
            let example = try file("Examples/Tags/Tests/TagsTests/\(name).swift")
            #expect(readme.contains("```swift\n" + example + "```"))
        }
    }

    @Test func thePackageAndCopyableExamplesIdentifyTheirOwnLicenses() throws {
        let bytes = Data(try file("capabilities.json").utf8)
        let inventory = try JSONDecoder().decode(Inventory.self, from: bytes)
        #expect(inventory.license == "MPL-2.0")
        #expect(inventory.copyableExamples.license == "MIT-0")
        #expect(inventory.copyableExamples.includesReadmeSnippets)
        let exampleLicense = inventory.copyableExamples.directory + "/LICENSE"
        let readme = try file("README.md")
        #expect(readme.contains("[MPL-2.0](LICENSE)"))
        #expect(readme.contains("[MIT-0](\(exampleLicense))"))
        #expect(try file("LICENSE").hasPrefix("Mozilla Public License Version 2.0"))
        #expect(try file(exampleLicense).hasPrefix("MIT No Attribution"))
    }

    @Test func compatibilitySeparatesLocalChecksFromPlatformAndDesktopClaims() throws {
        let bytes = Data(try file("capabilities.json").utf8)
        let inventory = try JSONDecoder().decode(Inventory.self, from: bytes)
        let compatibility = inventory.compatibility
        #expect(!compatibility.preconditions.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        let commands = inventory.commands.filter { $0.command == "make compatibility" }
        #expect(commands.map(\.usesDesktop) == [false])

        // Classify each action and observation by name. Other capability lists
        // share a contract. Examples and studies describe the evidence separately.
        let root = try #require(JSONSerialization.jsonObject(with: bytes) as? [String: Any])
        let separate = [
            "actions", "observations", "examples", "visibleExamples", "pairedWorkflows", "localOnly",
        ]
        let groups = root.keys.filter { root[$0] is [String] && !separate.contains($0) }
        let expected = inventory.actions + inventory.observations + groups
        let covered = compatibility.contracts.flatMap(\.covers)
        #expect(covered.sorted() == expected.sorted())
        #expect(Set(covered).count == covered.count)
        for contract in compatibility.contracts {
            try #require(!contract.covers.isEmpty)
            #expect(!contract.unsupported.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            if contract.covers.contains("requiresVisibleSession") {
                #expect(contract.covers == ["requiresVisibleSession"])
                #expect(contract.guaranteed == nil && contract.platformDependent == nil)
            } else {
                let local = try #require(contract.guaranteed)
                let variable = try #require(contract.platformDependent)
                #expect(!local.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                #expect(!variable.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        #expect(inventory.requiresVisibleSession.contains("Segmented control and stepper activation"))
        #expect(inventory.requiresVisibleSession.contains { $0.contains("VoiceOver") })
    }

    @Test func commandAndFailureInventoryStayCurrent() throws {
        let bytes = Data(try file("capabilities.json").utf8)
        let inventory = try JSONDecoder().decode(Inventory.self, from: bytes)
        #expect(inventory.schema == 2)
        #expect(Set(inventory.arrowKeyFlags) == ["function", "numericPad"])
        #expect(Set(inventory.adjustments) == Set(Element.Adjustment.allCases.map(\.rawValue)))
        #expect(inventory.actions.contains("element.requestAdjustment(_:)"))
        #expect(inventory.actions.contains("element.focus(requiringCenterHit:)"))
        #expect(inventory.actions.contains("host.typePrintableASCII(_:)"))
        #expect(inventory.actions.contains("locator.wait(timeout:until:)"))
        #expect(inventory.actions.contains("locator.wait(forCount:timeout:)"))
        #expect(inventory.actions.contains("locator.waitForRemoval(timeout:after:)"))
        #expect(!inventory.keys.contains("shiftTab"))
        #expect(inventory.observations.contains("element.atLookup"))
        #expect(inventory.observations.contains("observation.isEligibleForEditing"))
        #expect(inventory.observations.contains("element.isFocused"))
        #expect(inventory.observations.contains("locator.read()"))
        #expect(inventory.actions.contains("element.placeCaretAtCenter(requiringStableIndex:)"))
        #expect(inventory.actions.contains("element.selectAllText()"))
        #expect(inventory.actions.contains("element.sendMouse(_:modifiers:)"))
        #expect(inventory.observations.contains("element.textSelection"))
        #expect(inventory.observations.contains("element.geometry"))
        #expect(inventory.observations.contains("element.textFits"))
        for entry in [
            "element.textLayout", "element.overlaps(_:)", "element.hasTruncatedGlyphs",
            "AnnouncementRecorder.messages(in:)",
        ] {
            #expect(inventory.observations.contains(entry))
        }
        #expect(inventory.observations.contains("element.tableSnapshot"))
        #expect(inventory.actions.contains("element.performKeyEquivalent(_:modifiers:)"))
        #expect(inventory.actions.contains("element.performKeyEquivalent(command:)"))
        #expect(inventory.actions.contains("host.requireResponsiveness(maximumGap:_:)"))
        #expect(inventory.observations.contains("element.customActionNames"))
        #expect(Set(inventory.checkStates) == ["off", "on", "mixed"])
        #expect(
            Set(inventory.locatorMethods) == [
                "withChild", "withDescendant", "exactlyOne", "atMostOne", "oneOrMore", "all", "read",
                "wait",
                "waitForTable", "requireAbsence", "waitForRemoval",
            ])
        #expect(inventory.commands.contains { $0.command == "make replay" && !$0.usesDesktop })
        #expect(inventory.commands.contains { $0.command == "make appearances" && !$0.usesDesktop })
        #expect(inventory.commands.contains { $0.command == "make drawing" && !$0.usesDesktop })
        #expect(inventory.commands.contains { $0.command == "make stress" && !$0.usesDesktop })
        #expect(inventory.commands.contains { $0.command == "make sampling" && !$0.usesDesktop })
        #expect(inventory.absence.contains("requireAbsence(for:maximumSampleGap:)"))
        #expect(inventory.commands.contains { $0.command == "make sanitize" && !$0.usesDesktop })
        #expect(inventory.commands.contains { $0.command == "make sdk-check" && !$0.usesDesktop })
        let guides = [
            inventory.componentTests.guide, inventory.comparison, inventory.independentControllers.guide,
        ]
        #expect(guides == ["README.md", "Verification/README.md", "Verification/Independent/README.md"])
        let migration = inventory.migration
        #expect(migration.usesDesktopWithVisibleFlag)
        #expect(!inventory.visibleExamples.contains(migration.visible))
        let study = [
            migration.guide, migration.evidence, migration.moonRabbit, migration.hidden, migration.visible,
        ]
        for path in inventory.examples + inventory.visibleExamples + guides + study {
            #expect(try !file(path).isEmpty)
        }
        #expect(Set(inventory.errorReasons) == Set(AppKitTestError.Reason.allCases.map(\.rawValue)))
        #expect(Set(inventory.keys) == Set(AppKitHost.Key.allCases.map(\.rawValue)))
        #expect(inventory.queries == ["byRole", "button", "searchField", "staticText"])
        let visible = inventory.commands.filter(\.usesDesktop).map(\.command)
        #expect(
            visible == [
                "make desktop-probe", "make caret-study", "make checkbox-study", "make fitted-study",
                "make compare",
            ])
        let makefile = try file("Makefile")
        for entry in inventory.commands {
            let name = entry.command.split(separator: " ").last.map(String.init) ?? ""
            #expect(makefile.contains("\n" + name + ":"))
        }
    }

    private func file(_ path: String) throws -> String {
        try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
    }
}

private struct Inventory: Decodable {
    struct Compatibility: Decodable {
        struct Contract: Decodable {
            let covers: [String]
            let guaranteed: String?
            let platformDependent: String?
            let unsupported: String
        }

        let preconditions: String
        let contracts: [Contract]
    }

    struct Command: Decodable {
        let command: String
        let usesDesktop: Bool
    }

    struct CopyableExamples: Decodable {
        let license: String
        let directory: String
        let includesReadmeSnippets: Bool
    }

    struct Guide: Decodable {
        let guide: String
    }

    struct Migration: Decodable {
        let guide: String
        let evidence: String
        let moonRabbit: String
        let hidden: String
        let visible: String
        let usesDesktopWithVisibleFlag: Bool
    }

    let migration: Migration
    let schema: Int
    let license: String
    let copyableExamples: CopyableExamples
    let compatibility: Compatibility
    let requiresVisibleSession: [String]
    let commands: [Command]
    let queries: [String]
    let checkStates: [String]
    let actions: [String]
    let observations: [String]
    let adjustments: [String]
    let arrowKeyFlags: [String]
    let locatorMethods: [String]
    let absence: String
    let examples: [String]
    let visibleExamples: [String]
    let comparison: String
    let componentTests: Guide
    let independentControllers: Guide
    let keys: [String]
    let errorReasons: [String]
}
