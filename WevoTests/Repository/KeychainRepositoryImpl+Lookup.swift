//
//  KeychainRepositoryImpl+Lookup.swift
//  WevoTests
//

import Foundation
@testable import Wevo

extension KeychainRepositoryImpl {
    /// For tests that use an ID for one identity only. The app always names the store.
    func getIdentity(id: UUID) throws -> Identity {
        let identities = try getIdentities(id: id)
        guard let identity = identities.p256 ?? identities.tagged else { throw KeychainError.itemNotFound }
        return identity
    }
}
