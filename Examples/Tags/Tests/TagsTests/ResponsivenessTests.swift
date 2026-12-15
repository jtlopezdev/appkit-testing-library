import AppKitTesting
import Tags
import XCTest

// SwiftPM runs these XCTest methods separately from the parallel Swift Testing
// cases. Run timing checks alone if other work shares your test's main actor.
final class ResponsivenessTests: XCTestCase {
    @MainActor
    func testAddingATagStaysResponsiveAndShowsNoValidationError() async {
        do {
            let host = try AppKitHost(TagEditor())
            defer { host.close() }
            try host.getByRole(.textField, name: "Tag").focus()
            try host.typeText("swift")
            let add = try host.getByRole(.button, name: "Add tag")
            let error = host.byRole(.staticText, name: "Enter a tag")

            try await host.requireResponsiveness(maximumGap: .milliseconds(500)) {
                try add.press()
                // Limit gaps in the actual UI reads as well as main-actor scheduling.
                try await error.requireAbsence(for: .milliseconds(550), maximumSampleGap: .milliseconds(250))
            }
            XCTAssertEqual(try host.getByRole(.staticText, name: "Added swift").value, "Added swift")
        } catch {
            // Report the original error even if AppKit runs other work during teardown.
            XCTFail(String(describing: error))
        }
    }
}
