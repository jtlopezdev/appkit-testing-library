import AppKitTesting
import Tags
import XCTest

final class TagEditorXCTests: XCTestCase {
    @MainActor
    func testEmptyTagShowsAnError() async {
        do {
            let host = try AppKitHost(TagEditor())
            defer { host.close() }
            try host.byRole(.button, name: "Add tag").exactlyOne().press(requiringCenterHit: true)
            let error = try host.byRole(.staticText, name: "Enter a tag").read()
            XCTAssertEqual(error.value, "Enter a tag")
            let field = try host.byRole(.textField, name: "Tag").exactlyOne()
            XCTAssertTrue(try field.hasFocusNow())
        } catch {
            // Report the original error even if AppKit runs other work during teardown.
            XCTFail(String(describing: error))
        }
    }
}
