import Foundation
import Testing

struct ComparisonRevisionTests {
    @Test func onlyTheOriginalCleanCheckoutCanSupplyEvidence() throws {
        let check = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Verification/comparison-revision.sh").path
        let files = FileManager.default
        let root = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try files.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? files.removeItem(at: root) }

        // Never execute the visible driver. Run only its Git preflight.
        func run(_ command: String, _ arguments: String...) throws -> String? {
            let task = Process()
            task.currentDirectoryURL = root
            task.executableURL = URL(fileURLWithPath: command)
            task.arguments = arguments
            task.environment = [
                "PATH": "/usr/bin:/bin", "GIT_CONFIG_GLOBAL": "/dev/null", "GIT_CONFIG_NOSYSTEM": "1",
                "GIT_CEILING_DIRECTORIES": root.deletingLastPathComponent().path,
            ]
            let output = Pipe()
            task.standardOutput = output
            task.standardError = FileHandle.nullDevice
            try task.run()
            let data = output.fileHandleForReading.readDataToEndOfFile()
            task.waitUntilExit()
            guard task.terminationStatus == 0 else { return nil }
            return String(decoding: data, as: UTF8.self).trimmingCharacters(in: .newlines)
        }

        let git = "/usr/bin/git"
        #expect(try run(check) == nil)
        try #require(run(git, "init", "-q") != nil)
        #expect(try run(check) == nil)
        try #require(run(git, "config", "user.name", "Fixture") != nil)
        try #require(run(git, "config", "user.email", "fixture@example.invalid") != nil)
        try #require(run(git, "commit", "-qm", "First", "--allow-empty") != nil)
        let revision = try #require(try run(git, "rev-parse", "HEAD"))
        #expect(try run(check) == revision)
        #expect(try run(check, revision) != nil)
        try #require(run(git, "config", "status.showUntrackedFiles", "no") != nil)
        let file = root.appendingPathComponent("input")
        try Data("untracked".utf8).write(to: file)
        #expect(try run(check) == nil)
        try #require(run(git, "add", "input") != nil)
        #expect(try run(check, revision) == nil)
        try #require(run(git, "commit", "-qm", "Second") != nil)
        #expect(try run(check, revision) == nil)
        let current = try #require(try run(check))
        try Data("modified".utf8).write(to: file)
        #expect(try run(check, current) == nil)
    }
}
