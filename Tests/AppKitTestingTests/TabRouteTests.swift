import AppKit
import AppKitTesting
import Testing

@MainActor
struct TabRouteTests {
    enum Field: CaseIterable { case text, search, combo }
    enum Link: CaseIterable { case direct, disabled, hidden }
    enum Direction: CaseIterable {
        case forward, backward, shifted

        @MainActor
        func send(to host: AppKitHost) throws {
            switch self {
            case .forward: try host.pressKey(.tab)
            case .backward: try host.pressKey(.shiftTab)
            case .shifted: try host.pressKey(.tab, modifiers: .shift)
            }
        }
    }

    @Test(arguments: Field.allCases, Direction.allCases)
    func aTabCannotConsultAnotherWindowOrCommitAnEdit(field: Field, direction: Direction) throws {
        for link in Link.allCases {
            let form = try TabForm(field)
            defer { form.close() }
            form.connect(to: form.foreign, via: link, direction: direction)
            expectFailure(.isolation) { try direction.send(to: form.host) }
            try form.checkPendingEdit()
        }
    }

    @Test(arguments: Direction.allCases, [false, true])
    func changingTheKeyLoopDuringValidationStopsBeforeTab(_ direction: Direction, late: Bool) throws {
        let form = try TabForm(.text)
        defer { form.close() }
        form.connect(to: form.destination, via: .disabled, direction: direction)
        let field = try #require(form.source as? RouteField)
        form.receiver.onValidation = {
            let redirect = { form.connect(to: form.foreign, via: .disabled, direction: direction) }
            if late { field.onRead = redirect } else { redirect() }
        }
        defer { field.onRead = nil }
        expectFailure(.stale) { try direction.send(to: form.host) }
        #expect(form.receiver.onValidation == nil && field.onRead == nil)
        try form.checkPendingEdit()
    }

    @Test(arguments: Direction.allCases)
    func appKitStillChoosesTheNextEligibleLocalField(_ direction: Direction) throws {
        for link in Link.allCases {
            let form = try TabForm(.text)
            defer { form.close() }
            form.connect(to: form.destination, via: link, direction: direction)
            try direction.send(to: form.host)
            let destination = try form.host.byRole(.textField, name: "Quantity").exactlyOne()
            #expect(try destination.hasFocusNow())
            #expect(form.receiver.commits == 1)
            #expect(form.source.stringValue == "8")
            #expect(form.foreign.consulted == 0)
            try form.host.typePrintableASCII("3")
            #expect(form.destination.currentEditor()?.string == "3")
            try form.host.checkIsolation()
            try form.other.checkIsolation()
        }
    }

    @Test(arguments: Direction.allCases, [true, false])
    func anOpenKeyViewChainMustBeCheckedInTheRequestedDirection(
        _ direction: Direction, foreignAhead: Bool
    ) throws {
        let form = try TabForm(.text)
        defer { form.close() }
        // An ordinary cycle reaches the same views in either direction. Leave
        // both ends open so traversing the wrong way changes the decision.
        for field in [form.source, form.destination, form.skip, form.foreign] {
            field.nextKeyView = nil
        }
        let foreignIsNext = (direction == .forward) == foreignAhead
        let previous = foreignIsNext ? form.destination : form.foreign
        let next = foreignIsNext ? form.foreign : form.destination
        previous.nextKeyView = form.source
        form.source.nextKeyView = next
        try #require(form.source.previousKeyView === previous && form.source.nextKeyView === next)
        // AppKit can insert subviews before a field. The ends need only
        // stay separate, regardless of those implementation views.
        try #require(previous.previousKeyView !== next && next.nextKeyView !== previous)
        if foreignAhead {
            expectFailure(.isolation) { try direction.send(to: form.host) }
            try form.checkPendingEdit()
        } else {
            try direction.send(to: form.host)
            #expect(form.foreign.consulted == 0)
            #expect(form.receiver.commits == 1)
            #expect(form.destination.currentEditor() === form.source.window?.firstResponder)
            try form.host.typePrintableASCII("3")
            #expect(form.destination.currentEditor()?.string == "3")
            #expect(form.foreign.window?.firstResponder === form.originalResponder)
            try form.host.checkIsolation()
            try form.other.checkIsolation()
        }
    }

    @Test func typingAndOptionTabLeaveTheKeyLoopAlone() throws {
        let form = try TabForm(.text)
        defer { form.close() }
        form.connect(to: form.foreign, via: .direct)
        try form.host.typePrintableASCII("7")
        try form.host.pressKey(.tab, modifiers: .option)
        #expect(form.editor.string == "87\t")
        #expect(form.source.currentEditor() === form.editor)
        #expect(form.receiver.commits == 0)
        #expect(form.foreign.consulted == 0)
        try form.host.checkIsolation()
        try form.other.checkIsolation()
    }
}

@MainActor
private final class TabForm {
    let host: AppKitHost
    let other: AppKitHost
    let source: NSTextField
    let skip = NSTextField(string: "")
    let destination = NSTextField(string: "0")
    let foreign = ProbeField(string: "Unrelated")
    let receiver = CommitReceiver()
    let editor: NSText
    let originalResponder: NSResponder?

    init(_ field: TabRouteTests.Field) throws {
        switch field {
        case .text: source = RouteField()
        case .search:
            let search = NSSearchField()
            search.sendsWholeSearchString = true
            source = search
        case .combo: source = NSComboBox()
        }
        let root = NSView()
        for (index, view) in [source, skip, destination].enumerated() {
            view.frame = NSRect(x: 20, y: 240 - index * 50, width: 180, height: 26)
            root.addSubview(view)
        }
        source.setAccessibilityLabel("Price")
        destination.setAccessibilityLabel("Quantity")
        source.cell?.sendsActionOnEndEditing = true
        source.target = receiver
        source.action = #selector(CommitReceiver.record)
        host = try AppKitHost(root)
        other = try AppKitHost(foreign)
        originalResponder = foreign.window?.firstResponder
        // Use the actual shared editor, including the combo box's native client.
        try #require(source.window?.makeFirstResponder(source) == true)
        try host.typePrintableASCII("8")
        editor = try #require(source.currentEditor())
        try #require(editor.string == "8" && receiver.commits == 0)
        foreign.consulted = 0
    }

    func connect(
        to target: NSTextField, via link: TabRouteTests.Link,
        direction: TabRouteTests.Direction = .forward
    ) {
        let (first, last) = direction == .forward ? (source, target) : (target, source)
        if link == .direct {
            first.nextKeyView = last
        } else {
            skip.isEnabled = link != .disabled
            skip.isHidden = link == .hidden
            first.nextKeyView = skip
            skip.nextKeyView = last
        }
        last.nextKeyView = first
    }

    func checkPendingEdit() throws {
        #expect(foreign.consulted == 0)
        #expect(foreign.window?.firstResponder === originalResponder)
        #expect(receiver.commits == 0)
        #expect(source.currentEditor() === editor)
        #expect(source.window?.firstResponder === editor)
        #expect(editor.string == "8")
        #expect(destination.currentEditor() == nil)
        try host.checkIsolation()
        try other.checkIsolation()
    }

    func close() {
        receiver.onValidation = nil
        for field in [source, destination, skip, foreign] { field.nextKeyView = nil }
        host.close()
        other.close()
    }
}

private final class RouteField: NSTextField {
    var onRead: (() -> Void)?
    override var target: AnyObject? {
        get {
            let value = super.target
            let update = onRead
            onRead = nil
            update?()
            return value
        }
        set { super.target = newValue }
    }
}

private final class ProbeField: NSTextField {
    var consulted = 0
    override var acceptsFirstResponder: Bool {
        consulted += 1
        return super.acceptsFirstResponder
    }
}

@MainActor
private final class CommitReceiver: NSObject {
    var commits = 0
    var onValidation: (() -> Void)?
    @objc func record() { commits += 1 }
    nonisolated override func responds(to selector: Selector!) -> Bool {
        if selector == #selector(record) {
            MainActor.assumeIsolated {
                let update = onValidation
                onValidation = nil
                update?()
            }
        }
        return super.responds(to: selector)
    }
}
