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
    #expect(try pin.get().checkState == .off)
    try pin.get().press(requiringCenterHit: true)
    #expect(try pin.get().checkState == .on)
}
