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

    @Test func commandAndFailureInventoryStayCurrent() throws {
        let bytes = Data(try file("capabilities.json").utf8)
        let inventory = try JSONDecoder().decode(Inventory.self, from: bytes)
        #expect(inventory.schema == 2)
        #expect(Set(inventory.arrowKeyFlags) == Set(ArrowKeyFlags.allCases.map(\.rawValue)))
        #expect(Set(inventory.adjustments) == Set(Adjustment.allCases.map(\.rawValue)))
        #expect(inventory.actions.contains("element.adjust(_:)"))
        #expect(inventory.actions.contains("element.placeCaretAtCenter()"))
        #expect(inventory.actions.contains("element.placeCaretAtCenterIfStable()"))
        #expect(inventory.actions.contains("element.selectAllText()"))
        #expect(inventory.actions.contains("element.sendMouseSequence(draggingThrough:)"))
        #expect(inventory.actions.contains("element.sendMouseSequence(draggingThrough:modifiers:)"))
        #expect(inventory.actions.contains("element.sendLinearDrag(to:steps:modifiers:)"))
        #expect(inventory.actions.contains("element.sendDoubleClick(modifiers:)"))
        #expect(inventory.actions.contains("element.performKeyEquivalent(_:modifiers:)"))
        #expect(inventory.actions.contains("element.performKeyEquivalent(command:)"))
        #expect(inventory.actions.contains("host.requireResponsiveness(maximumGap:_:)"))
        #expect(inventory.observations.contains("element.customActionNames()"))
        #expect(Set(inventory.checkStates) == Set(CheckState.allCases.map(\.rawValue)))
        #expect(
            Set(inventory.locatorMethods) == [
                "withChild", "withDescendant", "get", "query", "all", "wait", "waitForCount",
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
        for path in inventory.examples + inventory.visibleExamples + guides {
            #expect(try !file(path).isEmpty)
        }
        #expect(Set(inventory.errorReasons) == Set(AppKitTestError.Reason.allCases.map(\.rawValue)))
        #expect(Set(inventory.keys) == Set(Key.allCases.map(\.rawValue)))
        #expect(
            Set(inventory.queries) == [
                "getByRole", "getAllByRole", "queryByRole", "queryAllByRole", "findByRole", "byRole",
            ])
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

    let schema: Int
    let license: String
    let copyableExamples: CopyableExamples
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
