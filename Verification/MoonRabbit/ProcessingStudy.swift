// SPDX-FileCopyrightText: 2026 AppKitTesting contributors
// SPDX-License-Identifier: MPL-2.0

import AppKit
import AppKitTesting
import Testing

@testable import MoonRabbit

@MainActor
@Suite(.serialized)
struct ReadIdentityStudy {
    @Test func scenarios() async throws {
        let changes: [PublicationStudy.Change] = [
            .stable, .paintRead, .paintReadSession, .paintReadEdit, .paintSame, .paintIntake,
            .paintIntakeEdit, .storageReadPage, .willRead,
        ]
        for change in changes {
            try await PublicationStudy().inspect(change, tracking: { $0.liveFind?.studyAttempt })
        }
    }
}

@MainActor
@Suite(.serialized)
struct ProcessingStudy {
    @Test func scenarios() async throws {
        let changes: [PublicationStudy.Change] = [
            .stable, .willFocus, .willRead, .willEdit, .willSame, .willIntake, .willIntakeEdit,
            .didFocus, .storedEdit, .storageReadPage,
        ]
        for order in Order.allCases {
            for change in changes {
                try await PublicationStudy().inspect(change, probe: Probe(order))
            }
        }
    }

    private enum Order: String, CaseIterable {
        case baseline, early, late, occupied, restored
    }

    @MainActor
    private final class Probe: TextProcessingProbe {
        private let order: Order
        private let gate = FindWillCheck()
        private let sentinel = FindWillCheck()
        private var storage: NSTextStorage?
        private var view: PrismTerminalView?
        var label: String { order.rawValue }

        init(_ order: Order) {
            self.order = order
        }

        func beforeObservers(
            _ view: PrismTerminalView, storage: NSTextStorage, record: @escaping (String, String) -> Void
        ) throws {
            try #require(storage.delegate == nil && view.studyApproval == nil)
            self.view = view
            self.storage = storage
            gate.observe = { record("g", $0.string) }
            sentinel.observe = { record("s", $0.string) }
            if order == .occupied { storage.delegate = sentinel }
            if order == .early { install() }
        }

        func afterObservers() {
            if order == .late || order == .occupied { install() }
        }

        private func install() {
            guard let storage, storage.delegate == nil else { return }
            storage.delegate = gate
            view?.studyApproval = gate
        }

        func check() throws {
            let storage = try #require(storage)
            let view = try #require(view)
            try #require(gate.action == nil && sentinel.action == nil)
            switch order {
            case .early, .late:
                try #require(storage.delegate === gate && view.studyApproval === gate)
            case .occupied:
                try #require(storage.delegate === sentinel && view.studyApproval == nil)
            case .baseline, .restored:
                try #require(storage.delegate == nil && view.studyApproval == nil)
            }
        }

        func close() {
            gate.observe = nil
            sentinel.observe = nil
            if view?.studyApproval === gate { view?.studyApproval = nil }
            if storage?.delegate === gate || storage?.delegate === sentinel { storage?.delegate = nil }
        }
    }
}
