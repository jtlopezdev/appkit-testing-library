// SPDX-FileCopyrightText: 2026 AppKitTesting contributors
// SPDX-License-Identifier: MPL-2.0

import AppKit
import AppKitTesting
import Testing

@MainActor
struct ObservationContractTests {
    @Test func transparentLabelStillFitsAndNamesUseCanonicalEquality() throws {
        let root = NSView()
        let label = NSTextField(labelWithString: "e\u{301}")
        root.addSubview(label)
        label.sizeToFit()
        let host = try AppKitHost(root)
        defer { host.close() }
        let name = "\u{e9}"
        let result = try host.staticText(name)
        let matched = try #require(result.atLookup.name)
        #expect(matched == name)
        #expect(!matched.utf8.elementsEqual(name.utf8))
        label.alphaValue = 0
        let layout = try result.textLayout
        #expect(layout.fitEstimate == .fits)
        #expect(layout.fitsWithoutClipping)
        #expect(layout.isFullyVisible == layout.fitsWithoutClipping)
        #expect(label.alphaValue == 0)
    }

    @Test func borrowedWindowReportsEachFailedConditionWithoutItsTitle() throws {
        _ = NSApplication.shared
        let window = ReportingWindow(
            contentRect: NSRect(x: 0, y: 0, width: 180, height: 80),
            styleMask: .titled, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        window.title = "private"
        for flag in ["visible", "key", "main"] {
            window.report = flag
            let error = #expect(throws: AppKitTestError.self) {
                let host = try AppKitHost(window: window)
                defer { host.close() }
                try host.checkIsolation()
            }
            window.report = nil
            #expect(error?.reason == .isolation)
            #expect(error?.description.contains("borrowed") == true)
            #expect(error?.description.contains("\(flag)=true") == true)
            #expect(error?.description.contains("private") == false)
        }
    }

    @Test func isolationGetterCanCloseABorrowedHostDuringAnnouncementRead() throws {
        _ = NSApplication.shared
        let window = ReportingWindow(
            contentRect: NSRect(x: 0, y: 0, width: 180, height: 80),
            styleMask: .titled, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let host = try AppKitHost(window: window)
        defer { host.close() }
        let recorder = AnnouncementRecorder()
        recorder.record(window, "Ready")
        window.onMainCheck = { [weak host] in host?.close() }
        expectFailure(.closed) { _ = try recorder.requests(in: host) }
        #expect(recorder.snapshot(for: window).totalCount == 1)
    }

    @Test func ownedPresentationAttemptIsReportedEvenThoughBlocked() throws {
        let root = NSView()
        let host = try AppKitHost(root)
        defer { host.close() }
        let window = try #require(root.window)
        window.makeKey()
        #expect(!window.isVisible)
        let error = #expect(throws: AppKitTestError.self) { try host.checkIsolation() }
        #expect(error?.reason == .isolation)
        #expect(error?.description.contains("owned") == true)
        #expect(error?.description.contains("attemptedPresentation=true") == true)
    }
}

private final class ReportingWindow: NSWindow {
    var report: String?
    override var isVisible: Bool { report == "visible" }
    override var isKeyWindow: Bool { report == "key" }
    var onMainCheck: (() -> Void)?
    override var isMainWindow: Bool {
        onMainCheck?()
        return report == "main"
    }
}

extension ObservationContractTests {
    @Test func windowSnapshotsKeepOrderAndAccountForRedirectedAndReleasedRequests() throws {
        let recorder = AnnouncementRecorder()
        let window = makeWindow()
        defer { window.close() }
        weak var released: NSWindow?
        let redirected = try autoreleasepool {
            let root = NSView()
            let host = try AppKitHost(root)
            defer { host.close() }
            let other = try #require(root.window)
            released = other
            recorder.record(other, "private")
            let missed = recorder.snapshot(for: window)
            #expect(missed.totalCount == 1)
            #expect(missed.requests.isEmpty)
            #expect(missed.otherCount == 1)
            recorder.recordWithPriority(window, "One", .high)
            recorder.record(other, "extra")
            recorder.recordWithPriority(window, "One", .high)
            recorder.record(window, "Two")
            return recorder.snapshot(for: other)
        }
        #expect(released == nil)
        #expect(redirected.requests.map(\.message) == ["private", "extra"])
        #expect(!String(reflecting: redirected).contains("private"))
        let snapshot = recorder.snapshot(for: window)
        #expect(snapshot.requests.map(\.message) == ["One", "One", "Two"])
        #expect(snapshot.requests.map(\.priority) == [.high, .high, nil])
        #expect(snapshot.totalCount == 5)
        #expect(snapshot.otherCount == 2)
        recorder.record(window, "Later")
        #expect(snapshot.totalCount == 5)
        #expect(recorder.snapshot(for: window).totalCount == 6)
    }

    @Test func windowSnapshotDoesNotRequireOrBypassHostIsolation() throws {
        let root = NSView()
        let host = try AppKitHost(root)
        defer { host.close() }
        let window = try #require(root.window)
        let recorder = AnnouncementRecorder()
        recorder.record(window, "Ready")
        let snapshot = recorder.snapshot(for: window)
        #expect(try recorder.requests(in: host) == snapshot.requests)
        window.makeKey()
        expectFailure(.isolation) { _ = try recorder.requests(in: host) }
        #expect(recorder.snapshot(for: window) == snapshot)
        host.close()
        #expect(recorder.snapshot(for: window) == snapshot)
    }
}
