import AppKitTesting
import Foundation
import Testing

@MainActor
struct RecipeTests {
    @Test func opensTheSelectedSpaceFromTheReadme() async throws {
        let host = try AppKitHost(SpacePicker(fault: .pickerHealthy), size: SpacePicker.size)
        defer { host.close() }
        let filter = host.byRole(.textField, name: "Filter spaces", subrole: .searchField)
        try filter.exactlyOne().focus()
        try host.typePrintableASCII("a")
        try host.pressKey(.downArrow)
        try host.pressKey(.downArrow)
        try host.typePrintableASCII("t")

        let spaces = host.byRole(.table, name: "Spaces")
        let result = try await spaces.waitForTable { table in
            table.axRowCount == 2 && table.axSelectedRowIndexes == [1]
                && table.nativeSelectedRowIndexes == [1]
                && table.visibleRows.first { $0.index == 1 }?.staticTexts == ["Atlas", "Work"]
        }
        #expect(result.nativeRowCount == 2)
        try host.pressKey(.return)
        _ = try await host.byRole(.staticText, name: "Opened 1 Work").wait()
    }

    private let source = URL(fileURLWithPath: #filePath)
    private var root: URL {
        source.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    }

    private func snippet(_ marker: String) throws -> String {
        let markdown = try String(contentsOf: root.appendingPathComponent("README.md"), encoding: .utf8)
        let samples = markdown.components(separatedBy: "```swift\n")
            .dropFirst().compactMap { $0.components(separatedBy: "\n```").first }
        let matches = samples.filter { $0.contains(marker) }
        try #require(matches.count == 1, "Expected one README sample containing \(marker)")
        return try #require(matches.first)
    }

    @Test func guideUsesTheCheckedConsumerExamplesAndManifest() throws {
        let example = root.appendingPathComponent("Examples/Tags")
        let manifest = try String(
            contentsOf: example.appendingPathComponent("Package.swift"), encoding: .utf8)
        let package = try snippet(".package(name:")
        let product = try snippet(#"package: "AppKitTestingLibrary""#)
        // The guide places the dependency next to the consumer. Tags lives inside it.
        let sibling = "../appkit-testing-library"
        #expect(package.contains(sibling))
        #expect(manifest.contains(package.replacingOccurrences(of: sibling, with: "../..")))
        #expect(manifest.contains(product))

        // The remote client resolves the repository identity without the local alias.
        let remote = try snippet(".package(url:")
        let remoteProduct = try snippet(#"package: "appkit-testing-library""#)
        let expected = """
            .package(url: "https://github.com/jtlopezdev/appkit-testing-library.git",
                     .upToNextMinor(from: "0.8.0"))
            """
        #expect(remote == expected)
        #expect(
            remoteProduct
                == product.replacingOccurrences(of: "AppKitTestingLibrary", with: "appkit-testing-library"))

        for (file, marker, indentation) in [
            ("CheckboxTests", "func togglingPin", ""),
            ("TagEditorTests", "func addingATag", ""),
            ("ScopedEditTests", "func recordRow", ""),
            ("ValidationRecoveryTests", "let snapshot = recorder.snapshot(for: window)", "    "),
            ("SearchSubmissionTests", "let layout = try result.textLayout", "    "),
            ("DelayedReplyTests", "let replies = try ReplyQueue<String, String>", "    "),
            ("TagShortcutTests", "sampleDrawing(radius: 2)", "    "),
            ("TagStatusTests", "observeLayerInvalidation(of:", "    "),
            ("TagStatusTests", "verifyWindowDeclines(command:", "    "),
        ] {
            let block = try snippet(marker)
            let path = example.appendingPathComponent("Tests/TagsTests/\(file).swift")
            let test = try String(contentsOf: path, encoding: .utf8)
            let sample = block.replacingOccurrences(of: "\n", with: "\n" + indentation)
            #expect(test.contains(indentation + sample))
        }
    }

    @Test func guideRunsThePublishedTableSnippet() throws {
        let block = try snippet("spaces.waitForTable")
        let indented = block.components(separatedBy: "\n").map { $0.isEmpty ? "" : "        " + $0 }
        let test = try String(contentsOf: source, encoding: .utf8)
        #expect(test.contains(indented.joined(separator: "\n")))
    }
}
