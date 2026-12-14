import AppKitTesting
import Foundation
import Testing

@MainActor
struct RecipeTests {
    @Test func opensTheSelectedSpaceFromTheReadme() async throws {
        let host = try AppKitHost(SpacePicker(fault: .pickerHealthy), size: SpacePicker.size)
        defer { host.close() }
        try host.getByRole(.textField, name: "Filter spaces", subrole: .searchField).focus()
        try host.typeText("a")
        try host.pressKey(.downArrow)
        try host.pressKey(.downArrow)
        try host.typeText("t")

        let spaces = host.byRole(.table, name: "Spaces")
        let result = try await spaces.waitForTable { table in
            table.axRowCount == 2 && table.axSelectedRowIndexes == [1]
                && table.nativeSelectedRowIndexes == [1]
                && table.visibleRows.first { $0.index == 1 }?.staticTexts == ["Atlas", "Work"]
        }
        #expect(result.nativeRowCount == 2)
        try host.pressKey(.return)
        _ = try await host.findByRole(.staticText, name: "Opened 1 Work")
    }

    @Test func guideRunsThePublishedTableSnippet() throws {
        let source = URL(fileURLWithPath: #filePath)
        let readme = source.deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("README.md")
        let markdown = try String(contentsOf: readme, encoding: .utf8)
        let block = try #require(
            markdown.components(separatedBy: "```swift\n")
                .dropFirst().compactMap { $0.components(separatedBy: "\n```").first }
                .first { $0.contains("spaces.waitForTable") })
        let indented = block.components(separatedBy: "\n").map { $0.isEmpty ? "" : "        " + $0 }
        let test = try String(contentsOf: source, encoding: .utf8)
        #expect(test.contains(indented.joined(separator: "\n")))
    }
}
