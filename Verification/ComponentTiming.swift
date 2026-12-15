// Compiled only in a disposable copy of the consumer tests.
import AppKit
import Testing

@MainActor
private final class Windows: NSObject {
    private struct Reference {
        weak var window: NSWindow?
    }
    private var closed: [Reference] = []
    private var activation: [String] = []
    var count: Int { closed.count }
    var retained: Int { closed.filter { $0.window != nil }.count }

    override init() {
        super.init()
        for name in [
            NSWindow.willCloseNotification, NSApplication.didBecomeActiveNotification,
            NSWindow.didBecomeKeyNotification, NSWindow.didBecomeMainNotification,
            NSWindow.didChangeOcclusionStateNotification,
        ] {
            NotificationCenter.default.addObserver(
                self, selector: #selector(received), name: name, object: nil)
        }
    }

    @objc private func received(_ note: Notification) {
        if note.name == NSWindow.willCloseNotification, let window = note.object as? NSWindow {
            closed.append(Reference(window: window))
        } else if note.name != NSWindow.didChangeOcclusionStateNotification
            || (note.object as? NSWindow)?.isVisible == true
        {
            activation.append(note.name.rawValue)
        }
    }

    func check() throws {
        try #require(activation.isEmpty)
        if let app = NSApp {
            try #require(!app.isActive && app.keyWindow == nil && app.mainWindow == nil)
            let visible = app.windows.contains { $0.isVisible }
            try #require(!visible)
        }
    }
}

@Test @MainActor
func measuringFreshComponents() async throws {
    let tests: [(name: String, check: @MainActor () throws -> Void)] = [
        ("checkbox", { try togglingPinChangesItsAccessibleState() }),
        ("add tag", { try addingATagUpdatesTheConfirmation() }),
        (
            "recover with button",
            { try correctingAnEmptySubmissionUsesTheFocusLeftByValidation(useReturn: false) }
        ),
        (
            "recover with Return",
            { try correctingAnEmptySubmissionUsesTheFocusLeftByValidation(useReturn: true) }
        ),
        ("switch and save", { try enablingTagAlertsSavesThePreferenceWithoutOpeningDetails() }),
        ("binding on Tab", { try committingABoundTag(continuous: false) }),
        ("default shortcut", { try returnAddsTheCurrentTagThroughTheDefaultButton() }),
        ("custom actions", { try aDisabledNoteStillAdvertisesItsCustomActions() }),
        ("drag out", { try releasingOutsideCancelsRemoval(evenlySpaced: true) }),
        ("modified and double clicks", { try commandClickPinsAndDoubleClickOpensTheTag() }),
        ("live binding", { try committingABoundTag(continuous: true) }),
        ("table arrows", { try selectingTagsWithTheKeyboard(flags: .functionOnly) }),
        ("table prefix", { try selectingATagByTypingItsPrefix() }),
        ("replace draft", { try revisingATagUsesTheSelectedText() }),
        ("replace emoji", { try replacingAnEmojiPreservesTheAccentedTag() }),
        ("caret and select all", { try appendingAndReplacingATagUseDifferentSelections() }),
    ]

    let monitor = Windows()
    defer { NotificationCenter.default.removeObserver(monitor) }
    try monitor.check()
    let width = tests.count
    let names = Set(tests.map { $0.name })
    try #require(width == 16 && names.count == width)
    var samples = [[Double]](repeating: [], count: width)
    let clock = ContinuousClock()
    let warmup = 4
    let blocks = 4
    let rounds = width * blocks
    var positions = [[Int]](repeating: [Int](repeating: 0, count: width), count: width)
    var pairs = positions
    for row in -warmup..<rounds {
        // Across a block of rows each check takes every position and
        // immediately follows every other check once within a row.
        var previous: Int?
        for column in 0..<width {
            let offset = column.isMultiple(of: 2) ? -column / 2 : (column + 1) / 2
            let index = (row + offset + 2 * width) % width
            let test = tests[index]
            let before = monitor.count
            let elapsed = try clock.measure { try autoreleasepool(invoking: test.check) }
            try #require(monitor.count == before + 1, "\(test.name) should close one window")
            try monitor.check()
            if row >= 0 {
                positions[index][column] += 1
                if let previous { pairs[previous][index] += 1 }
                previous = index
                let parts = elapsed.components
                samples[index].append(Double(parts.seconds) * 1e3 + Double(parts.attoseconds) / 1e15)
            }
        }
        await Task.yield()
    }
    for _ in 0..<3 { await Task.yield() }
    try monitor.check()
    try #require(monitor.retained == 0)
    try #require(monitor.count == (rounds + warmup) * width)

    for index in tests.indices {
        try #require(positions[index].allSatisfy { $0 == blocks })
        for next in tests.indices {
            let expected = index == next ? 0 : blocks
            try #require(pairs[index][next] == expected)
        }
    }
    print("Closed \(monitor.count) windows, zero retained. \(rounds) measurements per check in ms")
    for (test, times) in zip(tests, samples) {
        try #require(times.count == rounds)
        let values = times.sorted()
        let middle = (values[rounds / 2 - 1] + values[rounds / 2]) / 2
        let p95 = values[(95 * rounds + 99) / 100 - 1]
        print(test.name, String(format: " median %.3f  p95 %.3f", middle, p95))
    }
}

// Check the setup separately, without adding a sleep to the timed examples.
@MainActor
private final class SearchOrder: NSObject {
    var tookTurn = false
    var started: [Bool] = []

    @objc func editingBegan(_ note: Notification) {
        guard note.object is NSSearchField else { return }
        started.append(tookTurn)
    }
}

@Test @MainActor
func startIncrementalSearchAfterEarlierWork() async throws {
    let observer = SearchOrder()
    NotificationCenter.default.addObserver(
        observer, selector: #selector(SearchOrder.editingBegan),
        name: NSControl.textDidBeginEditingNotification, object: nil)
    defer { NotificationCenter.default.removeObserver(observer) }
    DispatchQueue.main.async { observer.tookTurn = true }
    try await submittingASearchStartsOneLookupWhileItIsPending(timing: .afterIncrementalSearch)
    #expect(observer.started == [true])
}
