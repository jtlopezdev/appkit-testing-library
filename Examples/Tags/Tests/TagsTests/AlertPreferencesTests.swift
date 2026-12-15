import AppKit
import AppKitTesting
import Testing

@Test @MainActor
func enablingTagAlertsSavesThePreferenceWithoutOpeningDetails() throws {
    let panel = AlertPreferences()
    let host = try AppKitHost(panel)
    defer { host.close() }

    try #require(try host.getAllByRole(.button, name: "Tag alerts").count == 2)
    let toggle = host.byRole(.button, name: "Tag alerts", subrole: .switch)
    let before = try toggle.get()
    try #require(before.checkState == .off)
    try before.press(requiringCenterHit: true)

    let state = try toggle.get().checkState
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
