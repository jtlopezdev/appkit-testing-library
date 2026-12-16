import AppKit
import AppKitTesting
import Testing

@Test @MainActor
func enablingTagAlertsSavesThePreferenceWithoutOpeningDetails() throws {
    let panel = AlertPreferences()
    let host = try AppKitHost(panel)
    defer { host.close() }

    let buttons = try host.byRole(.button, name: "Tag alerts").oneOrMore()
    try #require(buttons.count == 2)
    let toggle = host.byRole(.button, name: "Tag alerts", subrole: .switch)
    let before = try toggle.exactlyOne()
    try #require(before.atLookup.checkState == .off)
    try before.press(requiringCenterHit: true)

    let state = try toggle.read().checkState
    #expect(state == .on)
    #expect(panel.saved == [true])
    #expect(panel.detailRequests == 0)
}

private final class AlertPreferences: NSStackView {
    private(set) var saved: [Bool] = []
    private(set) var detailRequests = 0

    init() {
        super.init(frame: .zero)
        let toggle = NSSwitch()
        toggle.setAccessibilityLabel("Tag alerts")
        toggle.target = self
        toggle.action = #selector(save)
        addArrangedSubview(NSButton(title: "Tag alerts", target: self, action: #selector(openDetails)))
        addArrangedSubview(toggle)
    }

    required init?(coder: NSCoder) { nil }

    @objc private func save(_ sender: NSSwitch) { saved.append(sender.state == .on) }
    @objc private func openDetails() { detailRequests += 1 }
}
