import AppKit
import AppKitTesting
import Tags
import Testing

@Test @MainActor
func theMinimumWidthKeepsTheAddButtonInsideTheEditor() throws {
    let editor = TagEditor()
    // Model a container that reserves room for the whole editor.
    let minimum = editor.view.widthAnchor.constraint(greaterThanOrEqualToConstant: 380)
    minimum.priority = .defaultHigh
    minimum.isActive = true
    let host = try AppKitHost(editor, size: NSSize(width: 400, height: 160))
    defer { host.close() }
    try #require(try host.contentSize == NSSize(width: 400, height: 160))

    let add = try host.button("Add tag")
    for width in [381, 380, 379] {
        let actual = try host.requestContentSize(NSSize(width: width, height: 160))
        #expect(actual == NSSize(width: max(380, width), height: 160))
        let geometry = try add.geometry
        #expect(!geometry.frame.isEmpty && geometry.visibleRect == geometry.frame)
    }
}
