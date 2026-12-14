import Foundation

struct Sample: Codable, Equatable {
    let step: String
    let text: String
    let enabled: Bool
    let cancel: Bool

    init(_ step: String, _ text: String, _ enabled: Bool, _ cancel: Bool) {
        self.step = step
        self.text = text
        self.enabled = enabled
        self.cancel = cancel
    }
}

struct Trace: Codable, Equatable {
    let scenario: String
    let method: String
    var samples: [Sample] = []
    var request = "None"
    var downs = 0
    var returns = 0
}
