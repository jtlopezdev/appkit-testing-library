import AppKit
import AppKitTesting
import Testing

@Test @MainActor
func togglingPinChangesItsAccessibleState() throws {
    let box = NSButton(checkboxWithTitle: "Pin", target: nil, action: nil)
    box.sizeToFit()
    let host = try AppKitHost(box, size: box.frame.size)
    defer { host.close() }

    let pin = host.byRole(.checkBox, name: "Pin")
    let before = try pin.exactlyOne()
    try #require(before.atLookup.checkState == .off)
    try before.press(requiringCenterHit: true)
    let after = try pin.read()
    #expect(after.checkState == .on)
}
