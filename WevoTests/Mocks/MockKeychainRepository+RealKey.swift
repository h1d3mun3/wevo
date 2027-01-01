//
//  MockKeychainRepository+RealKey.swift
//  WevoTests
//

import CryptoKit
import Foundation
import Testing
@testable import Wevo

extension MockKeychainRepository {
    /// Holds one identity, signs with its key, and verifies as the app does.
    static func holding(_ key: PrivateKeyMaterial) throws -> MockKeychainRepository {
        let keychain = MockKeychainRepository()
        keychain.realKey = key
        keychain.getIdentityResult = Identity(
            id: UUID(), nickname: "Me", publicKey: try key.publicKey, isTagged: key.suiteID != .p256V1
        )
        return keychain
    }

    /// Holds the key that a vector was signed with.
    static func holding(_ vector: SignedMessageV2Vectors.Key) throws -> MockKeychainRepository {
        let seed = Data(repeating: try #require(UInt8(vector.seed.prefix(2), radix: 16)), count: 32)
        let key = try MLDSA65.PrivateKey(seedRepresentation: seed, publicKey: nil)
        return try holding(PrivateKeyMaterial(suiteID: .mldsa65V1, bytes: key.integrityCheckedRepresentation))
    }
}
