// The two drivers share data types and the fixture, never lookup or action code.
enum Fault: String, CaseIterable, Codable, Sendable {
    case healthy
    case renamed, wrongRole, hidden, duplicate, disabled
    case missedCenter, resetToggle, staleEditFeedback, ignoredSubmit, doubleSubmit, wrongFocus
}

struct Check: Equatable, Codable, Sendable {
    let key: String
    let value: String?

    init(_ key: String, _ value: String?) {
        self.key = key
        self.value = value
    }
}

struct Run: Equatable, Codable, Sendable {
    let fault: Fault
    var checks: [Check] = []
    var mouseDowns: String?

    mutating func record(_ key: String, _ value: String?) {
        checks.append(Check(key, value))
    }
}
