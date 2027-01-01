//
//  KeychainRepositoryTests.swift
//  WevoTests
//

import Testing
import Foundation
import Security
@testable import Wevo

@Suite(.serialized)
struct KeychainRepositoryTests {

    /// Under service names of its own, so that no test here can reach a real identity.
    private func makeRepository() -> KeychainRepositoryImpl {
        KeychainRepositoryImpl(services: KeychainServices(prefix: "WevoTests.\(UUID().uuidString)"))
    }

    private func makePrivateKey() -> PrivateKeyMaterial {
        try! .make(.p256V1)
    }

    /// Helper to clean up Keychain after tests
    private func cleanUp(repo: KeychainRepositoryImpl, ids: [UUID]) {
        for id in ids {
            try? repo.deleteIdentityKey(id: id, isTagged: false)
        }
    }

    // MARK: - Listing

    @Test func testErrSecParamMeansNoItemsOnlyWhenTheQueryWithoutDataFindsNothing() {
        func meansNoItems(_ status: OSStatus, _ confirmation: OSStatus) -> Bool {
            KeychainRepositoryImpl.meansNoItems(status) { confirmation }
        }
        #expect(meansNoItems(errSecItemNotFound, errSecSuccess))
        #expect(meansNoItems(errSecParam, errSecItemNotFound))
        #expect(!meansNoItems(errSecParam, errSecSuccess))
        #expect(!meansNoItems(errSecParam, errSecParam))
        #expect(!meansNoItems(errSecAuthFailed, errSecItemNotFound))
    }

    // MARK: - CreateIdentity

    @Test func testCreateIdentityAndGetIdentity() throws {
        let repo = makeRepository()
        let id = UUID()
        let key = makePrivateKey()

        defer { cleanUp(repo: repo, ids: [id]) }

        try repo.createIdentity(id: id, nickname: "Alice", privateKey: key)

        let identity = try repo.getIdentity(id: id)
        #expect(identity.id == id)
        #expect(identity.nickname == "Alice")
        #expect(!identity.publicKey.isEmpty)
    }

    @Test func testCreateIdentityDuplicateThrows() throws {
        let repo = makeRepository()
        let id = UUID()
        let key = makePrivateKey()

        defer { cleanUp(repo: repo, ids: [id]) }

        try repo.createIdentity(id: id, nickname: "Alice", privateKey: key)

        #expect(throws: KeychainError.self) {
            try repo.createIdentity(id: id, nickname: "Alice", privateKey: key)
        }
    }

    // MARK: - GetAllIdentities

    @Test func testGetAllIdentitiesReturnsCreatedIdentities() throws {
        let repo = makeRepository()
        let id1 = UUID()
        let id2 = UUID()
        let key1 = makePrivateKey()
        let key2 = makePrivateKey()

        defer { cleanUp(repo: repo, ids: [id1, id2]) }

        try repo.createIdentity(id: id1, nickname: "Alice", privateKey: key1)
        try repo.createIdentity(id: id2, nickname: "Bob", privateKey: key2)

        let all = try repo.getAllIdentities()
        let ids = all.map(\.id)

        #expect(ids.contains(id1))
        #expect(ids.contains(id2))
    }

    // MARK: - GetIdentity

    @Test func testGetIdentityThrowsWhenNotFound() throws {
        let repo = makeRepository()

        #expect(throws: KeychainError.self) {
            try repo.getIdentity(id: UUID())
        }
    }

    // MARK: - GetPrivateKey

    @Test func testGetPrivateKeyReturnsCorrectKey() throws {
        let repo = makeRepository()
        let id = UUID()
        let key = makePrivateKey()

        defer { cleanUp(repo: repo, ids: [id]) }

        try repo.createIdentity(id: id, nickname: "Alice", privateKey: key)

        let retrievedKey = try repo.getPrivateKey(id: id, isTagged: false)
        #expect(retrievedKey == key)
    }

    @Test func testGetPrivateKeyThrowsWhenNotFound() throws {
        let repo = makeRepository()

        #expect(throws: KeychainError.self) {
            try repo.getPrivateKey(id: UUID(), isTagged: false)
        }
    }

    // MARK: - UpdateNickname

    @Test func testUpdateNicknameChangesNickname() throws {
        let repo = makeRepository()
        let id = UUID()
        let key = makePrivateKey()

        defer { cleanUp(repo: repo, ids: [id]) }

        try repo.createIdentity(id: id, nickname: "Alice", privateKey: key)
        try repo.updateNickname(id: id, isTagged: false, newNickname: "Bob")

        let identity = try repo.getIdentity(id: id)
        #expect(identity.nickname == "Bob")
    }

    @Test func testUpdateNicknameThrowsWhenNotFound() throws {
        let repo = makeRepository()

        #expect(throws: KeychainError.self) {
            try repo.updateNickname(id: UUID(), isTagged: false, newNickname: "Bob")
        }
    }

    // MARK: - DeleteIdentityKey

    @Test func testDeleteIdentityKeyRemovesIdentity() throws {
        let repo = makeRepository()
        let id = UUID()
        let key = makePrivateKey()

        try repo.createIdentity(id: id, nickname: "Alice", privateKey: key)
        try repo.deleteIdentityKey(id: id, isTagged: false)

        #expect(throws: KeychainError.self) {
            try repo.getIdentity(id: id)
        }
    }

    @Test func testDeleteIdentityKeyAlsoRemovesPrivateKey() throws {
        let repo = makeRepository()
        let id = UUID()
        let key = makePrivateKey()

        try repo.createIdentity(id: id, nickname: "Alice", privateKey: key)
        try repo.deleteIdentityKey(id: id, isTagged: false)

        #expect(throws: KeychainError.itemNotFound) {
            try repo.getPrivateKey(id: id, isTagged: false)
        }
    }

    // MARK: - DeleteAllIdentityKeys

    @Test func testDeleteAllIdentityKeysRemovesAll() throws {
        let repo = makeRepository()
        let id1 = UUID()
        let id2 = UUID()
        let key1 = makePrivateKey()
        let key2 = makePrivateKey()

        try repo.createIdentity(id: id1, nickname: "Alice", privateKey: key1)
        try repo.createIdentity(id: id2, nickname: "Bob", privateKey: key2)

        try repo.deleteAllIdentityKeys()

        // Confirm that the created Identities can no longer be retrieved
        #expect(throws: KeychainError.self) {
            try repo.getIdentity(id: id1)
        }
        #expect(throws: KeychainError.self) {
            try repo.getIdentity(id: id2)
        }
    }

    // MARK: - SignMessage & VerifySignature

    @Test func testSignAndVerifyRoundTrip() throws {
        let repo = makeRepository()
        let id = UUID()
        let key = makePrivateKey()

        defer { cleanUp(repo: repo, ids: [id]) }

        try repo.createIdentity(id: id, nickname: "Alice", privateKey: key)

        let message = Data("Hello, World!".utf8)
        let signature = try repo.signMessage(message, as: repo.getIdentity(id: id))

        // Verify using JWK public key string
        let publicKeyString = try key.publicKey
        let isValid = try repo.verifySignature(signature, for: message, withPublicKeyString: publicKeyString)

        #expect(isValid)
    }

    /// The identity may have been read before it was replaced.
    @Test(arguments: SignatureSuiteID.allCases)
    func testSignRefusesAnIdentityWithAnotherPublicKey(suiteID: SignatureSuiteID) throws {
        let repo = makeRepository()
        let id = UUID()
        defer { try? repo.deleteAllIdentityKeys() }
        try repo.createIdentity(id: id, nickname: "Alice", privateKey: .make(suiteID))
        let stale = Identity(
            id: id, nickname: "Alice", publicKey: try PrivateKeyMaterial.make(suiteID).publicKey,
            isTagged: suiteID != .p256V1
        )

        #expect(throws: OwnSignatureInvalidError.self) { try repo.signMessage(Data("message".utf8), as: stale) }
    }

    /// The metadata and the private key sync on their own. A tagged key is checked when it is read.
    @Test func testSignRefusesAStoredKeyThatDoesNotMatchTheMetadata() throws {
        let services = KeychainServices(prefix: "WevoTests.\(UUID().uuidString)")
        let repo = KeychainRepositoryImpl(services: services)
        let id = UUID(), otherID = UUID()
        defer { try? repo.deleteAllIdentityKeys() }
        try repo.createIdentity(id: id, nickname: "Alice", privateKey: makePrivateKey())
        try repo.createIdentity(id: otherID, nickname: "Bob", privateKey: makePrivateKey())
        let keys = KeychainItems(service: services.p256PrivateKey)
        try keys.replace(keys.data(id: otherID), id: id)

        #expect(throws: OwnSignatureInvalidError.self) {
            try repo.signMessage(Data("message".utf8), as: repo.getIdentity(id: id))
        }
    }

    /// Whatever spelling of its public key an identity has, it signs as before.
    @Test(arguments: [P256KeyVector.jwk] + P256KeyVector.otherVerifiableSpellings)
    func testSignAcceptsEverySpellingOfThePublicKey(publicKey: String) throws {
        let repo = makeRepository()
        let id = UUID()
        defer { cleanUp(repo: repo, ids: [id]) }
        try repo.createIdentity(
            id: id, nickname: "Alice", privateKey: PrivateKeyMaterial(suiteID: .p256V1, bytes: P256KeyVector.privateKey)
        )

        #expect(throws: Never.self) {
            try repo.signMessage(Data("message".utf8), as: Identity(id: id, nickname: "Alice", publicKey: publicKey))
        }
    }

    @Test func testVerifySignatureReturnsFalseForWrongMessage() throws {
        let repo = makeRepository()
        let id = UUID()
        let key = makePrivateKey()

        defer { cleanUp(repo: repo, ids: [id]) }

        try repo.createIdentity(id: id, nickname: "Alice", privateKey: key)

        let signature = try repo.signMessage(Data("original".utf8), as: repo.getIdentity(id: id))

        let publicKeyString = try key.publicKey
        let isValid = try repo.verifySignature(signature, for: Data("tampered".utf8), withPublicKeyString: publicKeyString)

        #expect(!isValid)
    }

    @Test func testVerifySignatureReturnsFalseForWrongKey() throws {
        let repo = makeRepository()
        let id = UUID()
        let key = makePrivateKey()
        let wrongKey = makePrivateKey()

        defer { cleanUp(repo: repo, ids: [id]) }

        try repo.createIdentity(id: id, nickname: "Alice", privateKey: key)

        let message = Data("Hello".utf8)
        let signature = try repo.signMessage(message, as: repo.getIdentity(id: id))

        let wrongPublicKeyString = try wrongKey.publicKey
        let isValid = try repo.verifySignature(signature, for: message, withPublicKeyString: wrongPublicKeyString)

        #expect(!isValid)
    }

    @Test func testVerifySignatureWithInvalidBase64Throws() throws {
        let repo = makeRepository()

        #expect(throws: KeychainError.self) {
            try repo.verifySignature("not-valid-base64!!!", for: Data("message".utf8), withPublicKeyString: "also-invalid!!!")
        }
    }

    // MARK: - MigrateKey

    @Test func testMigrateKeyPreservesIdentity() throws {
        let repo = makeRepository()
        let id = UUID()
        let key = makePrivateKey()

        defer { cleanUp(repo: repo, ids: [id]) }

        try repo.createIdentity(id: id, nickname: "Alice", privateKey: key)
        try repo.migrateKey(id: id)

        let identity = try repo.getIdentity(id: id)
        #expect(identity.id == id)
        #expect(identity.nickname == "Alice")

        let retrievedKey = try repo.getPrivateKey(id: id, isTagged: false)
        #expect(retrievedKey == key)
    }
}
