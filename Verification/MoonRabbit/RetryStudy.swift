// SPDX-FileCopyrightText: 2026 AppKitTesting contributors
// SPDX-License-Identifier: MPL-2.0

import AppKit
import AppKitTesting
import Darwin
import Testing

@testable import MoonRabbit

extension QueueStudy {
    private enum Output: String, CaseIterable { case once, twice, rebind }

    func changedOutput() async throws {
        for change in Output.allCases { try await retry(change) }
    }

    // A private pipe lets the real child emit another line while the field
    // editor keeps focus. Do not replace the terminal's source or admission.
    private func retry(_ change: Output) async throws {
        let files = FileManager.default
        let directory = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try files.createDirectory(
            at: directory, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? files.removeItem(at: directory) }
        let path = directory.appendingPathComponent("step").path
        try #require(!path.contains("'") && mkfifo(path, 0o600) == 0)
        let fd = open(path, O_RDWR | O_NONBLOCK | O_CLOEXEC)
        try #require(fd >= 0)
        let pipe = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? pipe.close() }
        let fixture = try HostedTerminal(
            setup: """
                echo qneedle
                /usr/bin/jot 3200
                echo ready-now
                IFS= read -r step < '\(path)' && echo first-change
                IFS= read -r step < '\(path)' && echo second-change
                """)
        defer { fixture.close() }
        try await fixture.waitForOutput("ready-now")
        let host = fixture.host
        let pane = fixture.left
        let view = pane.terminal
        let original = try #require(view.fileSession)
        let field = try fixture.openFind()
        let worker = try #require(view.liveFind?.worker)
        let watch = try field.watchFocus { view.fileSession }
        let replacement = PrismSession(frame: view.frame)
        defer {
            view.fileSession = original
            replacement.close()
        }
        let evidence = FindEvidence(worker, session: original, replacement: replacement)
        defer { evidence.stop() }
        let first = ReplyResultGate()
        let second = ReplyResultGate()
        let releases = try ReplyQueue<Int, Void>(in: host)
        var retired: [Bool] = []
        worker.studyHold = { await first.enter(releases) }
        worker.studyRetire = { retired.append($0) }
        defer {
            worker.studyHold = nil
            worker.studyRetire = nil
            first.finish()
            second.finish()
        }

        try field.typePrintableASCII("q")
        try await host.waitUntil("first projection", timeout: .seconds(8)) { releases.pendingIndices == [0] }
        try #require(!pane.output.contains("first-change") && worker.pending && retired.isEmpty)
        try #require(evidence.report(in: view) == "decisions=- installs=- final=-")
        let initial = try #require(view.displayedRevision)
        try pipe.write(contentsOf: Data("go\n".utf8))
        try await fixture.waitForOutput("first-change")
        let revised = try #require(view.displayedRevision)
        try #require(revised != initial && !original.isScrolledBack)
        try watch.verify()
        worker.studyHold = { await second.enter(releases) }
        try releases.respond(to: 0, with: ())
        try await host.waitUntil("retried projection", timeout: .seconds(8)) {
            releases.pendingIndices == [1]
        }
        worker.studyHold = nil
        try #require(retired == [false] && worker.pending && worker.studyNumber == 2)
        try #require(!original.isScrolledBack && !pane.output.contains("second-change"))
        try #require(evidence.report(in: view) == "decisions=1:retry installs=- final=-")
        try watch.verify()
        switch change {
        case .once: break
        case .twice:
            try pipe.write(contentsOf: Data("go\n".utf8))
            try await fixture.waitForOutput("second-change")
            let latest = try #require(view.displayedRevision)
            try #require(latest != revised)
            try watch.verify()
        case .rebind:
            view.fileSession = replacement
            watch.sample()
            view.fileSession = original
        }
        try #require(!original.isScrolledBack && view.fileSession === original)
        try releases.respond(to: 1, with: ())
        try await host.waitUntil("retry retirement", timeout: .seconds(8)) {
            retired.count == 2 && !worker.pending
        }
        try #require(retired == [false, false] && releases.deliveryOrder == [0, 1])
        try #require(worker.studyQueued == 0 && worker.studyNumber == 2)
        try #require(try field.isFocused && view.fileSession === original)
        try #require(try host.searchField("Find in Terminal").atLookup.value == "q")
        let state: String
        do {
            try watch.verify()
            state = "same"
        } catch let failure as AppKitTestError where failure.reason == .stale {
            state = "stale"
        }
        // Opaque terminal children prevent a global proof of absence.
        // Read the actual label even when detached from its stack.
        let bars = view.subviews.compactMap { $0 as? TerminalFindControls }
        try #require(bars.count == 1)
        let label = try #require(bars.first?.studyFeedback)
        let busy = !label.isHidden
        if busy {
            try #require(label.stringValue == "Output changed. Find again.")
            _ = try host.staticText("Output changed. Find again.")
        } else {
            try #require(label.stringValue.isEmpty)
        }
        let page = original.isScrolledBack ? "history" : "tail"
        try #require(original.isScrolledBack == pane.output.hasPrefix("qneedle"))
        if !original.isScrolledBack {
            try #require(pane.output.contains(change == .twice ? "second-change" : "first-change"))
        }
        let selected = view.selectedPlainText ?? "-"
        let end = "clears=\(worker.studyStarts) \(evidence.report(in: view))"
        try host.checkIsolation()
        print("ATL retry \(change.rawValue) \(state) \(page) \(selected) busy=\(busy) \(end)")
    }
}
