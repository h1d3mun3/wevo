//
//  MockKeychainRepository.swift
//  WevoTests
//
//  Created by hidemune on 3/10/26.
//

import Foundation
@testable import Wevo

class MockKeychainRepository: KeychainRepository {
    // MARK: - createIdentity
    var createIdentityCalled = false
    var createIdentityCallCount = 0
    var createIdentityError: Error?
    /// Runs in `createIdentity`, for what changes while it does.
    var onCreateIdentity: (() throws -> Void)?
    var createdIdentityID: UUID?
    var createdNickname: String?
    var createdPublicKey: String?
    var createdPrivateKey: PrivateKeyMaterial?

    // MARK: - replaceIdentity
    var hasUntaggedPrivateKeyResult = false
    var hasTaggedPrivateKeyResult = false
    var replaceIdentityError: Error?
    var replacedIdentityID: UUID?
    var replacedNickname: String?
    var replacedPublicKey: String?
    var replacedPrivateKey: PrivateKeyMaterial?

    // MARK: - getAllIdentities
    var getAllIdentitiesResult: [Identity] = []
    var getAllIdentitiesError: Error?

    // MARK: - getPrivateKey
    var getPrivateKeyResult: PrivateKeyMaterial?
    var getPrivateKeyError: Error?

    // MARK: - updateNickname
    var updateNicknameCalled = false
    var updateNicknameError: Error?
    var updatedNicknameID: UUID?
    var updatedNicknameIsTagged: Bool?
    var updatedNicknameValue: String?

    // MARK: - deleteIdentityKey
    var deleteIdentityKeyCalled = false
    var deleteIdentityKeyError: Error?
    var deletedIdentityID: UUID?
    var deletedIdentityIsTagged: Bool?

    // MARK: - deleteAllIdentityKeys
    var deleteAllIdentityKeysCalled = false
    var deleteAllIdentityKeysError: Error?

    // MARK: - migrateKey
    var migrateKeyCalled = false
    var migrateKeyError: Error?
    var migrateKeyCalledWithID: UUID?

    /// Who a test acts as, for helpers that return a mock. The mock itself does not use it.
    var identity = Identity(id: UUID(), nickname: "Me", publicKey: testKey("me"))

    /// If set, signatures are made with this key and verified for real, and the results below are not used.
    var realKey: PrivateKeyMaterial?

    // MARK: - signMessage
    var signMessageResult: String = ""
    var signMessageError: Error?
    /// The message as text, which every v1 message is.
    var signMessageCalledWithMessage: String?
    var signMessageCalledWithIdentity: Identity?

    // MARK: - verifySignature
    var verifySignatureResult: Bool = true
    var verifySignatureError: Error?
    /// Every message `verifySignature` was asked to check, in call order. Lets a test assert on the
    /// exact signed string a use case rebuilt, not merely on whether verification was attempted.
    var verifySignatureCalledWithMessages: [String] = []

    // MARK: - Protocol Implementation

    func createIdentity(id: UUID, nickname: String, publicKey: String, privateKey: PrivateKeyMaterial) throws {
        createIdentityCalled = true
        createIdentityCallCount += 1
        createdIdentityID = id
        createdNickname = nickname
        createdPublicKey = publicKey
        createdPrivateKey = privateKey

        try onCreateIdentity?()
        if let error = createIdentityError {
            throw error
        }
    }

    func hasPrivateKey(id: UUID, isTagged: Bool) throws -> Bool {
        isTagged ? hasTaggedPrivateKeyResult : hasUntaggedPrivateKeyResult
    }

    func replaceIdentity(id: UUID, nickname: String, publicKey: String, privateKey: PrivateKeyMaterial) throws {
        replacedIdentityID = id
        replacedNickname = nickname
        replacedPublicKey = publicKey
        replacedPrivateKey = privateKey

        if let error = replaceIdentityError {
            throw error
        }
    }

    func getAllIdentities() throws -> [Identity] {
        if let error = getAllIdentitiesError {
            throw error
        }
        return getAllIdentitiesResult
    }

    /// Answers from `getAllIdentitiesResult`.
    func getIdentities(id: UUID) throws -> (p256: Identity?, tagged: Identity?) {
        let identities = getAllIdentitiesResult.filter { $0.id == id }
        return (identities.first { !$0.isTagged }, identities.first(where: \.isTagged))
    }

    func getPrivateKey(id: UUID, isTagged: Bool) throws -> PrivateKeyMaterial {
        if let error = getPrivateKeyError {
            throw error
        }
        guard let result = getPrivateKeyResult else {
            throw KeychainError.itemNotFound
        }
        return result
    }

    func updateNickname(id: UUID, isTagged: Bool, newNickname: String) throws {
        updateNicknameCalled = true
        updatedNicknameID = id
        updatedNicknameIsTagged = isTagged
        updatedNicknameValue = newNickname

        if let error = updateNicknameError {
            throw error
        }
    }

    func addMissingTaggedMetadata(id: UUID, nickname: String, privateKey: PrivateKeyMaterial) throws {}

    func deleteIdentityKey(id: UUID, isTagged: Bool) throws {
        deleteIdentityKeyCalled = true
        deletedIdentityID = id
        deletedIdentityIsTagged = isTagged

        if let error = deleteIdentityKeyError {
            throw error
        }
    }

    func deleteAllIdentityKeys() throws {
        deleteAllIdentityKeysCalled = true

        if let error = deleteAllIdentityKeysError {
            throw error
        }
    }

    func migrateKey(id: UUID) throws {
        migrateKeyCalled = true
        migrateKeyCalledWithID = id

        if let error = migrateKeyError {
            throw error
        }
    }

    func signMessage(_ message: Data, as identity: Identity) throws -> String {
        signMessageCalledWithMessage = String(decoding: message, as: UTF8.self)
        signMessageCalledWithIdentity = identity

        if let error = signMessageError {
            throw error
        }
        if let realKey {
            return try realKey.signature(for: message).base64EncodedString()
        }
        return signMessageResult
    }

    func verifySignature(_ signature: String, for message: Data, withPublicKeyString publicKeyString: String) throws -> Bool {
        verifySignatureCalledWithMessages.append(String(decoding: message, as: UTF8.self))
        if let error = verifySignatureError {
            throw error
        }
        if realKey != nil {
            return try KeychainRepositoryImpl().verifySignature(signature, for: message, withPublicKeyString: publicKeyString)
        }
        return verifySignatureResult
    }
}
