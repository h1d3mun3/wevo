//
//  MockKeychainRepositoryWithCallCount.swift
//  WevoTests
//

import Foundation
@testable import Wevo

/// Wraps a `MockKeychainRepository` and returns different `verifySignature` results per call,
/// forwarding everything else unchanged. Composition rather than subclassing, so this type's
/// isolation doesn't have to match its base's (see ADR 0007).
final class MockKeychainRepositoryWithCallCount: KeychainRepository {
    private let base = MockKeychainRepository()
    var resultsPerCall: [Bool] = []
    private var callIndex = 0

    var verifySignatureError: Error? {
        get { base.verifySignatureError }
        set { base.verifySignatureError = newValue }
    }

    func createIdentity(id: UUID, nickname: String, publicKey: String, privateKey: PrivateKeyMaterial) throws {
        try base.createIdentity(id: id, nickname: nickname, publicKey: publicKey, privateKey: privateKey)
    }

    func hasPrivateKey(id: UUID, isTagged: Bool) throws -> Bool {
        try base.hasPrivateKey(id: id, isTagged: isTagged)
    }

    func replaceIdentity(id: UUID, nickname: String, publicKey: String, privateKey: PrivateKeyMaterial) throws {
        try base.replaceIdentity(id: id, nickname: nickname, publicKey: publicKey, privateKey: privateKey)
    }

    func getAllIdentities() throws -> [Identity] {
        try base.getAllIdentities()
    }

    func getIdentities(id: UUID) throws -> (p256: Identity?, tagged: Identity?) {
        try base.getIdentities(id: id)
    }

    func getPrivateKey(id: UUID, isTagged: Bool) throws -> PrivateKeyMaterial {
        try base.getPrivateKey(id: id, isTagged: isTagged)
    }

    func updateNickname(id: UUID, isTagged: Bool, newNickname: String) throws {
        try base.updateNickname(id: id, isTagged: isTagged, newNickname: newNickname)
    }

    func addMissingTaggedMetadata(id: UUID, nickname: String, privateKey: PrivateKeyMaterial) throws {
        try base.addMissingTaggedMetadata(id: id, nickname: nickname, privateKey: privateKey)
    }

    func deleteIdentityKey(id: UUID, isTagged: Bool) throws {
        try base.deleteIdentityKey(id: id, isTagged: isTagged)
    }

    func deleteAllIdentityKeys() throws {
        try base.deleteAllIdentityKeys()
    }

    func migrateKey(id: UUID) throws {
        try base.migrateKey(id: id)
    }

    func signMessage(_ message: Data, as identity: Identity) throws -> String {
        try base.signMessage(message, as: identity)
    }

    func verifySignature(_ signature: String, for message: Data, withPublicKeyString publicKeyString: String) throws -> Bool {
        if let error = verifySignatureError { throw error }
        defer { callIndex += 1 }
        guard callIndex < resultsPerCall.count else { return base.verifySignatureResult }
        return resultsPerCall[callIndex]
    }
}
