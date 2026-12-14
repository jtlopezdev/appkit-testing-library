// The two drivers share data types and the fixture, never lookup or action code.
enum Fault: String, CaseIterable, Codable, Sendable {
    case healthy
    case renamed, wrongRole, hidden, duplicate, disabled
    case missedCenter, resetToggle, staleEditFeedback, ignoredSubmit, doubleSubmit, wrongFocus

    case pickerHealthy, ignoredNavigation, lostIdentity, staleEmptyState
    case openedWhileEmpty, wrongDestination, doubleActivation, brokenReplacement

    var workflow: Workflow {
        switch self {
        case .healthy, .renamed, .wrongRole, .hidden, .duplicate, .disabled, .missedCenter, .resetToggle,
            .staleEditFeedback, .ignoredSubmit, .doubleSubmit, .wrongFocus:
            .form
        case .pickerHealthy, .ignoredNavigation, .lostIdentity, .staleEmptyState, .openedWhileEmpty,
            .wrongDestination, .doubleActivation, .brokenReplacement:
            .picker
        }
    }
}

enum Workflow: String, CaseIterable, Codable, Sendable {
    case form, picker

    var baseline: Fault { self == .form ? .healthy : .pickerHealthy }
}

struct Check: Equatable, Codable, Sendable {
    let key: String
    let value: String?

    static func == (lhs: Self, rhs: Self) -> Bool {
        guard lhs.key.utf8.elementsEqual(rhs.key.utf8) else { return false }
        switch (lhs.value, rhs.value) {
        case (.none, .none): return true
        case (.some(let a), .some(let b)): return a.utf8.elementsEqual(b.utf8)
        default: return false
        }
    }

    init(_ key: String, _ value: String?) {
        self.key = key
        self.value = value
    }
}

struct Run: Equatable, Codable, Sendable {
    let fault: Fault
    var checks: [Check] = []
    var mouseDowns: String?
    /// Deliberate pointer-only regression observed after all paired checks.
    var boundarySelection: String?
    var boundaryMouseDowns: String?
    var boundaryOutcome: String?

    mutating func record(_ key: String, _ value: String?) {
        checks.append(Check(key, value))
    }
}
