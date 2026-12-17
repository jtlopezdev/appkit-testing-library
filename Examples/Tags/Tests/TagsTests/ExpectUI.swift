import AppKitTesting
import Testing

extension AppKitHost {
    /// Copy this file into a Swift Testing target. Use only synthetic text
    /// in the expectation. The report excludes names and values.
    @MainActor
    func expectUI(
        _ expectation: StaticString, _ condition: @autoclosure () throws -> Bool,
        on target: Element? = nil,
        sourceLocation: SourceLocation = #_sourceLocation
    ) {
        let reason: String
        do {
            if try condition() { return }
            reason = "condition was false"
        } catch let error as AppKitTestError {
            reason = error.reason.rawValue
        } catch {
            reason = "observation threw"
        }
        let report = (try? failureReport(for: target)) ?? "Host unavailable"
        let heading = "Expected \(expectation) (\(reason))."
        Attachment.record(heading + "\n" + report, named: "AppKit.txt", sourceLocation: sourceLocation)
        let summary = report.split(separator: "\n").prefix(12).joined(separator: "\n")
        Issue.record("\(heading)\n\(summary)", sourceLocation: sourceLocation)
    }
}
