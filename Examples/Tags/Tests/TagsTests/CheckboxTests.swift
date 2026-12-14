import AppKit
import AppKitTesting
import Testing

@Test @MainActor
func togglingPinChangesItsAccessibleState() throws {
    let box = NSButton(checkboxWithTitle: "Pin", target: nil, action: nil)
    let host = try AppKitHost(box)
    defer { host.close() }

    let pin = host.byRole(.checkBox, name: "Pin")
    #expect(try pin.get().checkState == .off)
    try pin.get().press()
    #expect(try pin.get().checkState == .on)
}
