import AppKit
import AppKitTesting
import Testing

@Test(arguments: [true, false])
@MainActor
func committingABoundTag(continuous: Bool) throws {
    let draft = TagDraft()
    let name = NSTextField(string: "")
    name.setAccessibilityLabel("Tag")
    name.bind(
        .value, to: draft, withKeyPath: #keyPath(TagDraft.name),
        options: [.continuouslyUpdatesValue: continuous])
    let next = NSTextField(string: "")
    next.setAccessibilityLabel("Notes")
    let preview = NSTextField(labelWithString: "")
    preview.setAccessibilityIdentifier("preview")
    preview.bind(.value, to: draft, withKeyPath: #keyPath(TagDraft.name))
    let add = NSButton(title: "Add tag", target: draft, action: #selector(TagDraft.add))
    add.bind(.enabled, to: draft, withKeyPath: #keyPath(TagDraft.canAdd))

    let form = NSStackView(views: [name, next, preview, add])
    form.orientation = .vertical
    name.nextKeyView = next
    next.nextKeyView = name
    let host = try AppKitHost(form)
    defer {
        name.unbind(.value)
        preview.unbind(.value)
        add.unbind(.enabled)
        host.close()
    }

    let tag = host.byRole(.textField, name: "Tag")
    let summary = host.byRole(.staticText, identifier: "preview")
    let submit = host.byRole(.button, name: "Add tag")
    #expect(try !submit.read().isEnabled)
    try tag.exactlyOne().focusForEditing()
    try host.typePrintableASCII("red")
    let typed = try tag.read()
    #expect(typed.value == "red")
    let previewBeforeCommit = try summary.read()
    #expect(previewBeforeCommit.value == (continuous ? "red" : ""))
    #expect(try submit.read().isEnabled == continuous)
    #expect(draft.tags.isEmpty)

    try host.pressKey(.tab)
    #expect(try host.byRole(.textField, name: "Notes").exactlyOne().hasFocusNow())
    let previewAfterCommit = try summary.read()
    #expect(previewAfterCommit.value == "red")
    let button = try submit.exactlyOne()
    try #require(button.atLookup.isEnabled)
    try button.press(requiringCenterHit: true)
    #expect(draft.tags == ["red"])
    try host.checkIsolation()
}

@MainActor
private final class TagDraft: NSObject {
    @objc dynamic var name = "" {
        didSet { canAdd = name.count >= 3 }
    }
    @objc dynamic var canAdd = false
    var tags: [String] = []

    @objc func add(_ sender: NSButton) { tags.append(name) }
}
