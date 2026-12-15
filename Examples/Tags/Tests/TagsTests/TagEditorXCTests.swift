import AppKitTesting
import Tags
import XCTest

final class TagEditorXCTests: XCTestCase {
    @MainActor
    func testEmptyTagShowsAnError() async {
        do {
            let host = try AppKitHost(TagEditor())
            defer { host.close() }
            try host.getByRole(.button, name: "Add tag").press(requiringCenterHit: true)
            let error = try host.getByRole(.staticText, name: "Enter a tag")
            XCTAssertEqual(error.value, "Enter a tag")
            let field = try host.getByRole(.textField, name: "Tag")
            XCTAssertTrue(try field.hasFocus())
        } catch {
            // Report the original error even if AppKit runs other work during teardown.
            XCTFail(String(describing: error))
        }
    }
}
