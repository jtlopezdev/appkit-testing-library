import AppKitTesting
import Tags
import Testing

// Run separately from unrelated main-actor work. The observation period
// exceeds the scheduling budget, but leaves the main actor free to respond.
@Test @MainActor
func addingATagStaysResponsiveAndShowsNoValidationError() async throws {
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
    #expect(try host.getByRole(.staticText, name: "Added swift").value == "Added swift")
}
