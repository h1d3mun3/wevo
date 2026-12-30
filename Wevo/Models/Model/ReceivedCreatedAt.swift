//
//  ReceivedCreatedAt.swift
//  Wevo
//

import Foundation

/// `createdAt` as it was received. Once decoded as a `Date` its spelling is lost, so what decodes a
/// propose has to check the string of a v2 one itself.
nonisolated struct ReceivedCreatedAt: Decodable {
    private let createdAt: String

    func check() throws {
        guard SignedMessageV2.isValidTimestamp(createdAt) else {
            throw SignedMessageV2.InvalidInput.timestamp
        }
    }
}
